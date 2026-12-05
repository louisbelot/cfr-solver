type averaging = Simple | Weighted | Clipped of float | Full

let averaging_name = function
  | Simple -> "simple"
  | Weighted -> "weighted"
  | Clipped c -> Printf.sprintf "clipped-%g" c
  | Full -> "full"

type mirror = { off : int; kids : mirror array }

let leaf = { off = -1; kids = [||] }

let mirror root =
  let next = ref 0 in
  let rec go = function
    | Multi_tree.Leaf _ -> leaf
    | Chance (_, children) | Decision (_, children) ->
        let off = !next in
        next := off + Array.length children;
        { off; kids = Array.map go children }
  in
  let m = go root in
  (m, !next)

module Make (G : Multi.S) = struct
  type t = {
    tree : Multi_tree.t;
    regret : float array;
    current : float array;
    sum : float array;
    stamp : int array;
    reach : float array;
    vals : float array;
    ret : float array;
    out : float array;
    mirror : mirror;
    base : float array;
    rate : float;
    mean : bool;
    seen : int array;
    pooled : bool;
    rng : Rng.t;
    weighting : Cfr.algorithm;
    interval : int;
    averaging : averaging;
    mutable frozen : bool;
    mutable passes : int;
    mutable iterations : int;
    mutable touched : int;
  }

  let create ?(seed = 1) ?(weighting = Cfr.Vanilla) ?(interval = 1)
      ?(averaging = Simple) ?baseline ?(pooled = false) () =
    if Cfr.predictive weighting then
      invalid_arg "Multi_mccfr.create: predictive weighting";
    if interval < 1 then
      invalid_arg "Multi_mccfr.create: interval must be positive";
    (match averaging with
    | Clipped c when not (c >= 1.) ->
        invalid_arg "Multi_mccfr.create: clip must be at least 1"
    | _ -> ());
    Mccfr.check_baseline "Multi_mccfr" baseline;
    if baseline = Some Mccfr.Predictive then
      invalid_arg "Multi_mccfr.create: predictive baselines";
    if pooled && baseline = None then
      invalid_arg "Multi_mccfr.create: pooled needs a baseline";
    let tree = Multi_tree.build (module G) in
    let slots = Multi_tree.slots tree in
    let mirror, edges =
      match baseline with Some _ -> mirror tree.root | None -> (leaf, 0)
    in
    {
      tree;
      regret = Array.make slots 0.;
      current = Array.make slots 0.;
      sum = Array.make slots 0.;
      stamp = Array.make (Array.length tree.keys) (-1);
      reach = Array.make G.players 1.;
      vals = Array.make ((tree.height + 1) * tree.width) 0.;
      ret = [| 0. |];
      out = Array.make ((tree.height + 2) * G.players) 0.;
      mirror;
      base = Array.make (edges * G.players) 0.;
      rate = Mccfr.baseline_rate baseline;
      mean = baseline = Some Mean;
      seen =
        Array.make (if baseline = Some Mean then edges * G.players else 0) 0;
      pooled;
      rng = Rng.make seed;
      weighting;
      interval;
      averaging;
      frozen = false;
      passes = 0;
      iterations = 0;
      touched = 0;
    }

  let split t =
    {
      t with
      regret = Array.copy t.regret;
      current = Array.copy t.current;
      sum = Array.copy t.sum;
      stamp = Array.copy t.stamp;
      reach = Array.copy t.reach;
      vals = Array.copy t.vals;
      ret = [| 0. |];
      out = Array.copy t.out;
      base = Array.copy t.base;
      seen = Array.copy t.seen;
      rng = Rng.split t.rng;
    }

  let iterations t = t.iterations
  let touched t = t.touched
  let infosets t = Array.length t.tree.keys
  let tree t = t.tree

  let refresh t i =
    if (not t.frozen) && t.stamp.(i) <> t.passes then begin
      let base = t.tree.offset.(i) in
      let n = t.tree.offset.(i + 1) - base in
      let total = ref 0. in
      for k = base to base + n - 1 do
        total := !total +. Float.max t.regret.(k) 0.
      done;
      for k = base to base + n - 1 do
        t.current.(k) <-
          (if !total > 0. then Float.max t.regret.(k) 0. /. !total
           else 1. /. float_of_int n)
      done;
      t.stamp.(i) <- t.passes
    end

  let others t i p =
    let w = ref 1. in
    for j = 0 to G.players - 1 do
      if j <> i && j <> p then w := !w *. t.reach.(j)
    done;
    !w

  let weight t i p =
    match t.averaging with
    | Simple | Full -> 1.
    | Weighted -> 1. /. others t i p
    | Clipped c -> Float.min c (1. /. others t i p)

  let add_sums t i p base n =
    match t.averaging with
    | Full -> ()
    | Simple | Weighted | Clipped _ ->
        let w = weight t i p in
        for a = base to base + n - 1 do
          t.sum.(a) <- t.sum.(a) +. (w *. t.current.(a))
        done

  let rec walk t i learn node d =
    t.touched <- t.touched + 1;
    match node with
    | Multi_tree.Leaf u -> t.ret.(0) <- u.(i)
    | Chance (probs, children) ->
        walk t i learn
          children.(Rng.pick t.rng probs 0 (Array.length probs))
          (d + 1)
    | Decision (k, children) ->
        refresh t k;
        let p = t.tree.owner.(k) and base = t.tree.offset.(k) in
        let n = Array.length children in
        if p <> i then begin
          add_sums t i p base n;
          let a = Rng.pick t.rng t.current base n in
          let own = t.reach.(p) in
          t.reach.(p) <- own *. t.current.(base + a);
          walk t i learn children.(a) (d + 1);
          t.reach.(p) <- own
        end
        else begin
          let row = d * t.tree.width and v = ref 0. in
          for a = 0 to n - 1 do
            walk t i learn children.(a) (d + 1);
            t.vals.(row + a) <- t.ret.(0);
            v := !v +. (t.current.(base + a) *. t.ret.(0))
          done;
          if learn then
            for a = 0 to n - 1 do
              t.regret.(base + a) <-
                t.regret.(base + a) +. (t.vals.(row + a) -. !v)
            done;
          t.ret.(0) <- !v
        end

  let correct t lo hi m probs o n a d =
    let np = G.players in
    let here = d * np in
    let below = here + np in
    for j = lo to hi do
      let x = t.out.(below + j) and k = ((m.off + a) * np) + j in
      let v = ref (x -. t.base.(k)) in
      for c = 0 to n - 1 do
        v := !v +. (probs.(o + c) *. t.base.(((m.off + c) * np) + j))
      done;
      t.out.(here + j) <- !v;
      let r =
        if t.mean then begin
          t.seen.(k) <- t.seen.(k) + 1;
          1. /. float_of_int t.seen.(k)
        end
        else t.rate
      in
      t.base.(k) <- t.base.(k) +. (r *. (x -. t.base.(k)))
    done

  let rec vr t i lo hi node m d =
    t.touched <- t.touched + 1;
    let np = G.players in
    match node with
    | Multi_tree.Leaf u ->
        for j = lo to hi do
          t.out.((d * np) + j) <- u.(j)
        done
    | Chance (probs, children) ->
        let n = Array.length probs in
        let a = Rng.pick t.rng probs 0 n in
        vr t i lo hi children.(a) m.kids.(a) (d + 1);
        correct t lo hi m probs 0 n a d
    | Decision (k, children) ->
        refresh t k;
        let p = t.tree.owner.(k) and base = t.tree.offset.(k) in
        let n = Array.length children in
        if p <> i then begin
          add_sums t i p base n;
          let a = Rng.pick t.rng t.current base n in
          let own = t.reach.(p) in
          t.reach.(p) <- own *. t.current.(base + a);
          vr t i lo hi children.(a) m.kids.(a) (d + 1);
          t.reach.(p) <- own;
          correct t lo hi m t.current base n a d
        end
        else begin
          let row = d * t.tree.width in
          let here = d * np and below = (d + 1) * np in
          for j = lo to hi do
            t.out.(here + j) <- 0.
          done;
          for a = 0 to n - 1 do
            vr t i lo hi children.(a) m.kids.(a) (d + 1);
            t.vals.(row + a) <- t.out.(below + i);
            let s = t.current.(base + a) in
            for j = lo to hi do
              t.out.(here + j) <- t.out.(here + j) +. (s *. t.out.(below + j))
            done
          done;
          let v = t.out.(here + i) in
          for a = 0 to n - 1 do
            t.regret.(base + a) <- t.regret.(base + a) +. (t.vals.(row + a) -. v)
          done
        end

  let rec average t node =
    t.touched <- t.touched + 1;
    match node with
    | Multi_tree.Leaf _ -> ()
    | Chance (_, children) -> Array.iter (average t) children
    | Decision (k, children) ->
        refresh t k;
        let p = t.tree.owner.(k) and base = t.tree.offset.(k) in
        let own = t.reach.(p) in
        Array.iteri
          (fun a child ->
            let s = t.current.(base + a) in
            t.sum.(base + a) <- t.sum.(base + a) +. (own *. s);
            t.reach.(p) <- own *. s;
            average t child)
          children;
        t.reach.(p) <- own

  let pass t i learn =
    walk t i learn t.tree.root 0;
    t.passes <- t.passes + 1

  let full t =
    average t t.tree.root;
    t.passes <- t.passes + 1

  let traverse t i =
    if t.rate > 0. then begin
      let lo, hi = if t.pooled then (0, G.players - 1) else (i, i) in
      vr t i lo hi t.tree.root t.mirror 0;
      t.passes <- t.passes + 1
    end
    else pass t i true

  let discount t (pos, neg, avg) =
    if pos <> 1. || neg <> 1. then
      Array.iteri
        (fun k r -> t.regret.(k) <- (r *. if r > 0. then pos else neg))
        t.regret;
    if avg <> 1. then Array.iteri (fun k s -> t.sum.(k) <- s *. avg) t.sum

  let iterate t =
    for i = 0 to G.players - 1 do
      traverse t i
    done;
    if t.averaging = Full then full t;
    t.iterations <- t.iterations + 1;
    match t.weighting with
    | Vanilla -> ()
    | w ->
        if t.iterations mod t.interval = 0 then
          discount t (Cfr.discounts w (t.iterations / t.interval))

  let run t n =
    for _ = 1 to n do
      iterate t
    done

  let accumulate t i sigma =
    Array.iteri
      (fun k key ->
        let base = t.tree.offset.(k) and n = Array.length t.tree.labels.(k) in
        Array.blit (Strategy.probs sigma key ~n) 0 t.current base n)
      t.tree.keys;
    t.frozen <- true;
    if t.averaging = Full then full t else pass t i false;
    t.frozen <- false;
    Array.fill t.stamp 0 (Array.length t.stamp) (-1)

  let rows t a =
    Array.to_list
      (Array.mapi
         (fun k key ->
           let lo = t.tree.offset.(k) in
           (key, Array.sub a lo (t.tree.offset.(k + 1) - lo)))
         t.tree.keys)

  let regrets t = rows t t.regret
  let strategy_sums t = rows t t.sum

  let export t f a =
    let s = ref Strategy.empty in
    Array.iteri
      (fun k key ->
        let lo = t.tree.offset.(k) in
        let slice = Array.sub a lo (t.tree.offset.(k + 1) - lo) in
        s := Strategy.add key ~actions:t.tree.labels.(k) ~probs:(f slice) !s)
      t.tree.keys;
    !s

  let average_strategy t = export t Regret_matching.normalize t.sum
  let current_strategy t = export t Regret_matching.strategy t.regret
end
