module type GAME = sig
  include Game.S

  val public : history -> string
end

type kind = Leaf of float | Odds of float array | Act of int

type state = {
  id : int;
  kinds : kind array;
  next : int array array;
  pos : int array array;
  off : int array;
  succ : state array;
  infosets : int array;
  r0 : float array;
  r1 : float array;
  rc : float array;
  v : float array;
  vp : float array;
  xp : float array array;
  qs : float array;
}

module Make (G : GAME) = struct
  type group = { mutable members : G.history list; mutable size : int }

  type t = {
    root : state;
    table : Table.t;
    weighting : Cfr.algorithm;
    interval : int;
    epsilon : float;
    rng : Rng.t;
    base : float array;
    seen : int array;
    baseline : Mccfr.baseline option;
    predictive : bool;
    next : float array;
    xs : float array;
    states : int;
    histories : int;
    visited : bool array;
    mutable covered : int;
    mutable estimate : float;
    mutable iterations : int;
    mutable passes : int;
    mutable touched : int;
  }

  let build tree =
    let index = Hashtbl.create 1024 in
    Array.iteri
      (fun i (info : Tree.infoset) -> Hashtbl.replace index info.key i)
      tree.Tree.infosets;
    let home = Array.make (Array.length tree.infosets) (-1) in
    let edges = ref 0 and states = ref 0 and histories = ref 0 in
    let rec make hs =
      let id = !states in
      incr states;
      let hs = Array.of_list hs in
      let n = Array.length hs in
      histories := !histories + n;
      let groups = ref [] and lookup = Hashtbl.create 8 in
      let place h' =
        let key = G.public h' in
        let k, g =
          match Hashtbl.find_opt lookup key with
          | Some found -> found
          | None ->
              let found = (Hashtbl.length lookup, { members = []; size = 0 }) in
              Hashtbl.add lookup key found;
              groups := snd found :: !groups;
              found
        in
        g.members <- h' :: g.members;
        g.size <- g.size + 1;
        (k, g.size - 1)
      in
      let infosets = ref [] in
      let kinds = Array.make n (Leaf 0.)
      and next = Array.make n [||]
      and pos = Array.make n [||]
      and off = Array.make n 0 in
      Array.iteri
        (fun j h ->
          let children =
            match G.node h with
            | Game.Terminal u ->
                kinds.(j) <- Leaf u;
                []
            | Chance outcomes ->
                kinds.(j) <- Odds (Array.of_list (List.map fst outcomes));
                List.map snd outcomes
            | Decision { infoset; actions; _ } ->
                let i = Hashtbl.find index infoset in
                if home.(i) = -1 then begin
                  home.(i) <- id;
                  infosets := i :: !infosets
                end
                else if home.(i) <> id then
                  invalid_arg
                    ("Pos: infoset " ^ infoset ^ " spans public states");
                kinds.(j) <- Act i;
                List.map snd actions
          in
          let placed = Array.of_list (List.map place children) in
          next.(j) <- Array.map fst placed;
          pos.(j) <- Array.map snd placed;
          off.(j) <- !edges;
          edges := !edges + Array.length placed)
        hs;
      let succ =
        !groups |> List.rev
        |> List.map (fun g -> make (List.rev g.members))
        |> Array.of_list
      in
      {
        id;
        kinds;
        next;
        pos;
        off;
        succ;
        infosets = Array.of_list (List.rev !infosets);
        r0 = Array.make n 1.;
        r1 = Array.make n 1.;
        rc = Array.make n 1.;
        v = Array.make n 0.;
        vp = Array.make n 0.;
        xp = Array.map (fun a -> Array.make (Array.length a) 0.) next;
        qs = Array.make (Array.length succ) 0.;
      }
    in
    let root = make [ G.root ] in
    (root, !edges, !states, !histories)

  let create ?(seed = 1) ?(weighting = Cfr.Vanilla) ?(interval = 1)
      ?(epsilon = 1.) ?baseline () =
    if interval < 1 then invalid_arg "Pos.create: interval must be positive";
    if not (epsilon > 0. && epsilon <= 1.) then
      invalid_arg "Pos.create: epsilon must be in (0, 1]";
    if Cfr.predictive weighting then
      invalid_arg "Pos.create: predictive weighting";
    Mccfr.check_baseline "Pos" baseline;
    let tree = Tree.build (module G) in
    let root, edges, states, histories = build tree in
    let _, width = Tree.shape tree.root in
    let table = Table.create tree in
    {
      root;
      table;
      weighting;
      interval;
      epsilon;
      rng = Rng.make seed;
      base = Array.make (if baseline = None then 0 else edges) 0.;
      seen = Array.make (if baseline = Some Mean then edges else 0) 0;
      baseline;
      predictive = baseline = Some Predictive;
      next = Array.make (Table.slots table) 0.;
      xs = Array.make (max 1 width) 0.;
      states;
      histories;
      visited = Array.make states false;
      covered = 0;
      estimate = 0.;
      iterations = 0;
      passes = 0;
      touched = 0;
    }

  let clone t rng =
    {
      t with
      table = Table.copy t.table;
      rng;
      base = Array.copy t.base;
      seen = Array.copy t.seen;
      next = Array.copy t.next;
      xs = Array.copy t.xs;
      visited = Array.copy t.visited;
    }

  let split t = clone t (Rng.split t.rng)
  let iterations t = t.iterations
  let table t = t.table
  let touched t = t.touched
  let estimate t = t.estimate
  let states t = t.states
  let histories t = t.histories
  let covered t = t.covered
  let baseline t k = if Array.length t.base = 0 then 0. else t.base.(k)

  let learn t k u =
    let r =
      match t.baseline with
      | Some (Rate r) -> r
      | Some Mean ->
          t.seen.(k) <- t.seen.(k) + 1;
          1. /. float_of_int t.seen.(k)
      | Some Predictive | None -> 0.
    in
    if r > 0. then t.base.(k) <- t.base.(k) +. (r *. (u -. t.base.(k)))

  let predict t i =
    let tab = t.table in
    let lo = tab.offset.(i) and hi = tab.offset.(i + 1) in
    let total = ref 0. in
    for k = lo to hi - 1 do
      let r = Float.max tab.regret.(k) 0. in
      t.next.(k) <- r;
      total := !total +. r
    done;
    let n = float_of_int (hi - lo) in
    for k = lo to hi - 1 do
      t.next.(k) <- (if !total > 0. then t.next.(k) /. !total else 1. /. n)
    done

  let sample t s m =
    let qs = s.qs and tab = t.table in
    Array.fill qs 0 m 0.;
    let add c x = qs.(c) <- qs.(c) +. x in
    for j = 0 to Array.length s.kinds - 1 do
      let w = s.r0.(j) *. s.r1.(j) *. s.rc.(j) and next = s.next.(j) in
      if w > 0. then
        match s.kinds.(j) with
        | Leaf _ -> ()
        | Odds probs -> Array.iteri (fun a p -> add next.(a) (w *. p)) probs
        | Act i ->
            let base = tab.offset.(i) in
            Array.iteri (fun a c -> add c (w *. tab.current.(base + a))) next
    done;
    let total = Array.fold_left ( +. ) 0. qs and u = 1. /. float_of_int m in
    for c = 0 to m - 1 do
      let on = if total > 0. then qs.(c) /. total else u in
      qs.(c) <- (t.epsilon *. u) +. ((1. -. t.epsilon) *. on)
    done;
    let k = Rng.pick t.rng qs 0 m in
    (k, qs.(k))

  let rec walk t s full rq =
    let n = Array.length s.kinds and tab = t.table in
    t.touched <- t.touched + n;
    if not t.visited.(s.id) then begin
      t.visited.(s.id) <- true;
      t.covered <- t.covered + 1
    end;
    Array.iter (fun i -> Table.refresh tab i t.passes) s.infosets;
    let m = Array.length s.succ in
    let k, q =
      if full || m = 0 then (-1, 1.)
      else if t.epsilon = 1. then (Rng.int t.rng m, 1. /. float_of_int m)
      else sample t s m
    in
    let hit c = full || c = k in
    for j = 0 to n - 1 do
      let next = s.next.(j) and pos = s.pos.(j) in
      let set a p0 p1 pc =
        let c = next.(a) in
        if hit c then begin
          let s' = s.succ.(c) and p = pos.(a) in
          s'.r0.(p) <- p0;
          s'.r1.(p) <- p1;
          s'.rc.(p) <- pc
        end
      in
      match s.kinds.(j) with
      | Leaf _ -> ()
      | Odds probs ->
          Array.iteri
            (fun a pa -> set a s.r0.(j) s.r1.(j) (s.rc.(j) *. pa))
            probs
      | Act i ->
          let base = tab.offset.(i) in
          for a = 0 to Array.length next - 1 do
            let pa = tab.current.(base + a) in
            match tab.player.(i) with
            | P0 -> set a (s.r0.(j) *. pa) s.r1.(j) s.rc.(j)
            | P1 -> set a s.r0.(j) (s.r1.(j) *. pa) s.rc.(j)
          done
    done;
    if full then Array.iter (fun s' -> walk t s' true rq) s.succ
    else if m > 0 then walk t s.succ.(k) false (rq *. q);
    for j = 0 to n - 1 do
      let next = s.next.(j) and pos = s.pos.(j) and xp = s.xp.(j) in
      let na = Array.length next in
      for a = 0 to na - 1 do
        let e = s.off.(j) + a and c = next.(a) in
        let b = baseline t e in
        if hit c then begin
          let s' = s.succ.(c) and p = pos.(a) in
          let u = s'.v.(p) in
          t.xs.(a) <- b +. ((u -. b) /. q);
          if t.predictive then begin
            t.base.(e) <- s'.vp.(p);
            xp.(a) <- s'.vp.(p)
          end
          else learn t e u
        end
        else begin
          t.xs.(a) <- b;
          xp.(a) <- b
        end
      done;
      match s.kinds.(j) with
      | Leaf u ->
          s.v.(j) <- u;
          s.vp.(j) <- u
      | Odds probs ->
          let v = ref 0. and vp = ref 0. in
          for a = 0 to na - 1 do
            v := !v +. (probs.(a) *. t.xs.(a));
            vp := !vp +. (probs.(a) *. xp.(a))
          done;
          s.v.(j) <- !v;
          s.vp.(j) <- !vp
      | Act i ->
          let base = tab.offset.(i) in
          let v = ref 0. in
          for a = 0 to na - 1 do
            v := !v +. (tab.current.(base + a) *. t.xs.(a))
          done;
          s.v.(j) <- !v;
          let player = tab.player.(i) in
          let own, opp =
            match player with
            | P0 -> (s.r0.(j), s.r1.(j))
            | P1 -> (s.r1.(j), s.r0.(j))
          in
          let w = s.rc.(j) /. rq in
          let x = Game.sign player *. opp *. w and y = own *. w in
          for a = 0 to na - 1 do
            let k = base + a in
            tab.regret.(k) <- tab.regret.(k) +. (x *. (t.xs.(a) -. !v));
            tab.strategy_sum.(k) <-
              tab.strategy_sum.(k) +. (y *. tab.current.(k))
          done
    done;
    if t.predictive then begin
      Array.iter (predict t) s.infosets;
      for j = 0 to n - 1 do
        match s.kinds.(j) with
        | Act i ->
            let base = tab.offset.(i) and xp = s.xp.(j) in
            let vp = ref 0. in
            for a = 0 to Array.length xp - 1 do
              vp := !vp +. (t.next.(base + a) *. xp.(a))
            done;
            s.vp.(j) <- !vp
        | Leaf _ | Odds _ -> ()
      done
    end

  let pass t full =
    walk t t.root full 1.;
    t.estimate <- t.root.v.(0);
    t.passes <- t.passes + 1

  let traverse t = pass t false

  let finish t =
    t.iterations <- t.iterations + 1;
    match t.weighting with
    | Vanilla -> ()
    | w ->
        if t.iterations mod t.interval = 0 then
          Table.discount t.table (Cfr.discounts w (t.iterations / t.interval))

  let iterate t =
    traverse t;
    finish t

  let sweep t =
    pass t true;
    finish t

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
