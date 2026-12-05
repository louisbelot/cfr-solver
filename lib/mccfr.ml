type sampling = External | Outcome of { epsilon : float }

let outcome = Outcome { epsilon = 0.6 }

type baseline = Rate of float | Mean | Predictive

let check_baseline name = function
  | Some (Rate r) when not (r > 0. && r <= 1.) ->
      invalid_arg (name ^ ".create: baseline rate must be in (0, 1]")
  | _ -> ()

let baseline_rate = function
  | Some (Rate r) -> r
  | Some (Mean | Predictive) -> 1.
  | None -> 0.

let sampling_name = function
  | External -> "es"
  | Outcome { epsilon } -> Printf.sprintf "os(%g)" epsilon

type mirror = { off : int; kids : mirror array }

let leaf = { off = -1; kids = [||] }

let mirror root =
  let next = ref 0 in
  let rec go = function
    | Tree.Terminal _ -> leaf
    | Chance { children; _ } | Decision { children; _ } ->
        let off = !next in
        next := off + Array.length children;
        { off; kids = Array.map go children }
  in
  let m = go root in
  (m, !next)

module Make (G : Game.S) = struct
  type t = {
    root : Tree.node;
    table : Table.t;
    sampling : sampling;
    weighting : Cfr.algorithm;
    interval : int;
    rng : Rng.t;
    values : float array;
    weights : float array;
    ret : float array;
    width : int;
    mirror : mirror;
    base : float array;
    rate : float;
    mean : bool;
    seen : int array;
    eager : bool;
    predictive : bool;
    aheads : float array;
    next : float array;
    mutable ahead : float;
    mutable iterations : int;
    mutable passes : int;
    mutable touched : int;
  }

  let create ?(seed = 1) ?(weighting = Cfr.Vanilla) ?(interval = 1) ?baseline
      ?(eager = false) sampling =
    (match sampling with
    | Outcome { epsilon } when not (epsilon > 0. && epsilon <= 1.) ->
        invalid_arg "Mccfr.create: epsilon must be in (0, 1]"
    | _ -> ());
    check_baseline "Mccfr" baseline;
    if eager && baseline = Some Predictive then
      invalid_arg "Mccfr.create: predictive baselines cannot be eager";
    if interval < 1 then invalid_arg "Mccfr.create: interval must be positive";
    if Cfr.predictive weighting then
      invalid_arg "Mccfr.create: predictive weighting";
    let tree = Tree.build (module G) in
    let height, width = Tree.shape tree.root in
    let mirror, slots =
      match baseline with Some _ -> mirror tree.root | None -> (leaf, 0)
    in
    {
      root = tree.root;
      table = Table.create tree;
      sampling;
      weighting;
      interval;
      rng = Rng.make seed;
      values = Array.make (height * width) 0.;
      weights = Array.make (2 * (height + 1)) 1.;
      ret = [| 0. |];
      width;
      mirror;
      base = Array.make slots 0.;
      rate = baseline_rate baseline;
      mean = baseline = Some Mean;
      seen = Array.make (if baseline = Some Mean then slots else 0) 0;
      eager;
      predictive = baseline = Some Predictive;
      aheads = Array.make (height * width) 0.;
      next = Array.make width 0.;
      ahead = 0.;
      iterations = 0;
      passes = 0;
      touched = 0;
    }

  let clone shared rng t =
    {
      t with
      table = (if shared then Table.share t.table else Table.copy t.table);
      rng;
      values = Array.copy t.values;
      weights = Array.copy t.weights;
      ret = [| 0. |];
      base = Array.copy t.base;
      seen = Array.copy t.seen;
      aheads = Array.copy t.aheads;
      next = Array.copy t.next;
    }

  let split ?(shared = false) t = clone shared (Rng.split t.rng) t
  let copy ?(shared = false) t = clone shared (Rng.copy t.rng) t
  let iterations t = t.iterations
  let touched t = t.touched
  let table t = t.table

  let rec external_walk t i node d =
    t.touched <- t.touched + 1;
    match node with
    | Tree.Terminal u -> t.ret.(0) <- u
    | Chance { probs; children } ->
        external_walk t i
          children.(Rng.pick t.rng probs 0 (Array.length probs))
          (d + 1)
    | Decision { infoset; children } ->
        let tab = t.table in
        Table.refresh tab infoset t.passes;
        let base = tab.offset.(infoset) and n = Array.length children in
        if tab.player.(infoset) <> i then begin
          for k = base to base + n - 1 do
            tab.strategy_sum.(k) <- tab.strategy_sum.(k) +. tab.current.(k)
          done;
          external_walk t i children.(Rng.pick t.rng tab.current base n) (d + 1)
        end
        else begin
          let row = d * t.width and v = ref 0. in
          for a = 0 to n - 1 do
            external_walk t i children.(a) (d + 1);
            t.values.(row + a) <- t.ret.(0);
            v := !v +. (tab.current.(base + a) *. t.ret.(0))
          done;
          let sign = Game.sign i in
          for a = 0 to n - 1 do
            let k = base + a in
            tab.regret.(k) <-
              tab.regret.(k) +. (sign *. (t.values.(row + a) -. !v))
          done;
          t.ret.(0) <- !v
        end

  let rec outcome_walk t i epsilon node d =
    t.touched <- t.touched + 1;
    let w = 2 * d in
    let opp = t.weights.(w) and s = t.weights.(w + 1) in
    match node with
    | Tree.Terminal u -> t.ret.(0) <- u /. s
    | Chance { probs; children } ->
        t.weights.(w + 2) <- opp;
        t.weights.(w + 3) <- s;
        outcome_walk t i epsilon
          children.(Rng.pick t.rng probs 0 (Array.length probs))
          (d + 1)
    | Decision { infoset; children } ->
        let tab = t.table in
        Table.refresh tab infoset t.passes;
        let base = tab.offset.(infoset) and n = Array.length children in
        if tab.player.(infoset) <> i then begin
          for k = base to base + n - 1 do
            tab.strategy_sum.(k) <-
              tab.strategy_sum.(k) +. (opp *. tab.current.(k) /. s)
          done;
          let a = Rng.pick t.rng tab.current base n in
          let p = tab.current.(base + a) in
          t.weights.(w + 2) <- opp *. p;
          t.weights.(w + 3) <- s *. p;
          outcome_walk t i epsilon children.(a) (d + 1);
          t.ret.(0) <- t.ret.(0) *. p
        end
        else begin
          let a =
            if Rng.float t.rng < epsilon then Rng.int t.rng n
            else Rng.pick t.rng tab.current base n
          in
          let p = tab.current.(base + a) in
          let q = (epsilon /. float_of_int n) +. ((1. -. epsilon) *. p) in
          t.weights.(w + 2) <- opp;
          t.weights.(w + 3) <- s *. q;
          outcome_walk t i epsilon children.(a) (d + 1);
          let x = Game.sign i *. opp *. t.ret.(0) in
          for b = 0 to n - 1 do
            let k = base + b in
            tab.regret.(k) <-
              (tab.regret.(k) +. if b = a then x *. (1. -. p) else -.x *. p)
          done;
          t.ret.(0) <- t.ret.(0) *. p
        end

  let step t k =
    if t.mean then begin
      t.seen.(k) <- t.seen.(k) + 1;
      1. /. float_of_int t.seen.(k)
    end
    else t.rate

  let learn t m a u =
    let k = m.off + a in
    t.base.(k) <- t.base.(k) +. (step t k *. (u -. t.base.(k)))

  let forecast t m s o n a =
    let pa = t.ahead and p = ref 0. in
    for c = 0 to n - 1 do
      p := !p +. (s.(o + c) *. if c = a then pa else t.base.(m.off + c))
    done;
    t.base.(m.off + a) <- pa;
    t.ahead <- !p

  let matched t base n =
    let regret = t.table.regret and total = ref 0. in
    for a = 0 to n - 1 do
      let r = Float.max regret.(base + a) 0. in
      t.next.(a) <- r;
      total := !total +. r
    done;
    for a = 0 to n - 1 do
      t.next.(a) <-
        (if !total > 0. then t.next.(a) /. !total else 1. /. float_of_int n)
    done

  let sampled t m probs o n a u =
    if t.eager then learn t m a u;
    let v = ref (u -. t.base.(m.off + a)) in
    for c = 0 to n - 1 do
      v := !v +. (probs.(o + c) *. t.base.(m.off + c))
    done;
    if t.predictive then forecast t m probs o n a
    else if not t.eager then learn t m a u;
    !v

  let rec vr_external t i node m d =
    t.touched <- t.touched + 1;
    match node with
    | Tree.Terminal u ->
        t.ahead <- u;
        u
    | Chance { probs; children } ->
        let n = Array.length probs in
        let a = Rng.pick t.rng probs 0 n in
        sampled t m probs 0 n a
          (vr_external t i children.(a) m.kids.(a) (d + 1))
    | Decision { infoset; children } ->
        let tab = t.table in
        Table.refresh tab infoset t.passes;
        let base = tab.offset.(infoset) and n = Array.length children in
        if tab.player.(infoset) <> i then begin
          for k = base to base + n - 1 do
            tab.strategy_sum.(k) <- tab.strategy_sum.(k) +. tab.current.(k)
          done;
          let a = Rng.pick t.rng tab.current base n in
          sampled t m tab.current base n a
            (vr_external t i children.(a) m.kids.(a) (d + 1))
        end
        else begin
          let row = d * t.width and v = ref 0. in
          for a = 0 to n - 1 do
            let x = vr_external t i children.(a) m.kids.(a) (d + 1) in
            t.values.(row + a) <- x;
            t.aheads.(row + a) <- t.ahead;
            v := !v +. (tab.current.(base + a) *. x)
          done;
          let sign = Game.sign i in
          for a = 0 to n - 1 do
            let k = base + a in
            tab.regret.(k) <-
              tab.regret.(k) +. (sign *. (t.values.(row + a) -. !v))
          done;
          if t.predictive then begin
            matched t base n;
            let p = ref 0. in
            for a = 0 to n - 1 do
              p := !p +. (t.next.(a) *. t.aheads.(row + a))
            done;
            t.ahead <- !p
          end;
          !v
        end

  let rec vr_outcome t i epsilon node m w =
    t.touched <- t.touched + 1;
    match node with
    | Tree.Terminal u ->
        t.ahead <- u;
        u
    | Chance { probs; children } ->
        let n = Array.length probs in
        let a = Rng.pick t.rng probs 0 n in
        sampled t m probs 0 n a
          (vr_outcome t i epsilon children.(a) m.kids.(a) w)
    | Decision { infoset; children } ->
        let tab = t.table in
        Table.refresh tab infoset t.passes;
        let base = tab.offset.(infoset) and n = Array.length children in
        if tab.player.(infoset) <> i then begin
          for k = base to base + n - 1 do
            tab.strategy_sum.(k) <-
              tab.strategy_sum.(k) +. (w *. tab.current.(k))
          done;
          let a = Rng.pick t.rng tab.current base n in
          sampled t m tab.current base n a
            (vr_outcome t i epsilon children.(a) m.kids.(a) w)
        end
        else begin
          let a =
            if Rng.float t.rng < epsilon then Rng.int t.rng n
            else Rng.pick t.rng tab.current base n
          in
          let p = tab.current.(base + a) in
          let q = (epsilon /. float_of_int n) +. ((1. -. epsilon) *. p) in
          let u = vr_outcome t i epsilon children.(a) m.kids.(a) (w /. q) in
          if t.eager then learn t m a u;
          let b c = t.base.(m.off + c) in
          let corrected = b a +. ((u -. b a) /. q) in
          let x c = if c = a then corrected else b c in
          let v = ref 0. in
          for c = 0 to n - 1 do
            v := !v +. (tab.current.(base + c) *. x c)
          done;
          let sw = Game.sign i *. w in
          for c = 0 to n - 1 do
            tab.regret.(base + c) <- tab.regret.(base + c) +. (sw *. (x c -. !v))
          done;
          if t.predictive then begin
            matched t base n;
            forecast t m t.next 0 n a
          end
          else if not t.eager then learn t m a u;
          !v
        end

  let traverse t i =
    (match (t.sampling, t.rate > 0.) with
    | External, false -> external_walk t i t.root 0
    | Outcome { epsilon }, false -> outcome_walk t i epsilon t.root 0
    | External, true -> ignore (vr_external t i t.root t.mirror 0)
    | Outcome { epsilon }, true ->
        ignore (vr_outcome t i epsilon t.root t.mirror 1.));
    t.passes <- t.passes + 1

  let iterate t =
    traverse t P0;
    traverse t P1;
    t.iterations <- t.iterations + 1;
    match t.weighting with
    | Vanilla -> ()
    | w ->
        if t.iterations mod t.interval = 0 then
          Table.discount t.table (Cfr.discounts w (t.iterations / t.interval))

  let run t n =
    for _ = 1 to n do
      iterate t
    done

  let baselines t = Array.copy t.base
  let average_strategy t = Table.average_strategy t.table
  let current_strategy t = Table.current_strategy t.table
  let regrets t = Table.regrets t.table
  let strategy_sums t = Table.strategy_sums t.table
end
