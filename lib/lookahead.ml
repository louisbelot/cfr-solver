open Leduc_tree

type root =
  | Ranges of float array * float array
  | Gadget of {
      player : Game.player;
      range : float array;
      alternatives : float array;
    }

type leaf = position -> float array -> float array -> float array * float array
type evaluator = float array -> float array -> float array * float array
type solver = position -> float array -> float array -> evaluator

type snapshot = {
  r0 : float array;
  r1 : float array;
  v0 : float array;
  v1 : float array;
}

type view = Average | Best of Game.player
type query = Current | Mean | Solved

type mean = {
  s0 : float array;
  s1 : float array;
  mutable w : float;
  mutable last : float array;
}

type mode = Train of Game.player * float | View of view

type t = {
  tree : Leduc_tree.t;
  n : int;
  mutable root : root;
  leaf : leaf option;
  solver : solver option;
  query : query;
  means : mean option array array;
  regret : float array array;
  sum : float array array;
  gadget_regret : float array;
  gadget_sum : float array;
  cfv : float array array array;
  mutable weight : float;
  round1 : float array array;
  boards : float array array array;
  wins : float array array array;
  mutable iterations : int;
  mutable leaf_calls : int;
}

let has_leaves (tree : Leduc_tree.t) =
  Leduc_tree.fold
    (fun found -> function Leaf _ -> true | _ -> found)
    false tree.root

let create ?leaf ?solver ?(query = Current) (tree : Leduc_tree.t) root =
  let n = tree.deck.ranks in
  (match root with
  | Ranges (r0, r1) ->
      if Array.length r0 <> n || Array.length r1 <> n then
        invalid_arg "Lookahead.create: range size"
  | Gadget { range; alternatives; _ } ->
      if Array.length range <> n || Array.length alternatives <> n then
        invalid_arg "Lookahead.create: gadget size");
  if Option.is_none leaf && has_leaves tree then
    invalid_arg "Lookahead.create: depth-limited tree needs a leaf function";
  if query = Solved && Option.is_none solver then
    invalid_arg "Lookahead.create: solved queries need a solver";
  let regret = Array.make tree.size [||] and sum = Array.make tree.size [||] in
  Leduc_tree.fold
    (fun () -> function
      | Decision { id; actions; _ } ->
          regret.(id) <- Array.make (n * Array.length actions) 0.;
          sum.(id) <- Array.make (n * Array.length actions) 0.
      | _ -> ())
    () tree.root;
  {
    tree;
    n;
    root;
    leaf;
    solver;
    query;
    means = Array.init 2 (fun _ -> Array.make tree.size None);
    regret;
    sum;
    gadget_regret = Array.make (2 * n) 0.;
    gadget_sum = Array.make (2 * n) 0.;
    cfv =
      Array.init 2 (fun _ -> Array.init tree.size (fun _ -> Array.make n 0.));
    weight = 0.;
    round1 = Leduc_tree.pairs tree.deck None;
    boards = Array.init n (fun b -> Leduc_tree.pairs tree.deck (Some b));
    wins = Array.init n (fun b -> Leduc_tree.wins tree.deck b);
    iterations = 0;
    leaf_calls = 0;
  }

let normalize x n k =
  let p = Array.make (n * k) (1. /. float_of_int k) in
  for c = 0 to n - 1 do
    let total = ref 0. in
    for a = 0 to k - 1 do
      total := !total +. x.((c * k) + a)
    done;
    if !total > 0. then
      for a = 0 to k - 1 do
        p.((c * k) + a) <- x.((c * k) + a) /. !total
      done
  done;
  p

let times a m r =
  let n = Array.length r in
  let out = Array.make n 0. in
  for i = 0 to n - 1 do
    let row = m.(i) in
    let s = ref 0. in
    for j = 0 to n - 1 do
      s := !s +. (row.(j) *. r.(j))
    done;
    out.(i) <- a *. !s
  done;
  out

let times_t a m r =
  let n = Array.length r in
  let out = Array.make n 0. in
  for i = 0 to n - 1 do
    let x = a *. r.(i) and row = m.(i) in
    if x <> 0. then
      for j = 0 to n - 1 do
        out.(j) <- out.(j) +. (row.(j) *. x)
      done
  done;
  out

let scale a v = Array.map (fun x -> a *. x) v

let add_into acc v =
  for i = 0 to Array.length acc - 1 do
    acc.(i) <- acc.(i) +. v.(i)
  done

let policy t mode id k =
  match mode with
  | Train _ -> normalize t.regret.(id) t.n k
  | View _ -> normalize t.sum.(id) t.n k

let accumulate t id p w r0 r1 =
  let slot = t.means.(match p with Game.P0 -> 0 | P1 -> 1) in
  let m =
    match slot.(id) with
    | Some m -> m
    | None ->
        let m =
          {
            s0 = Array.make t.n 0.;
            s1 = Array.make t.n 0.;
            w = 0.;
            last = Array.make t.n 0.;
          }
        in
        slot.(id) <- Some m;
        m
  in
  let before = m.w in
  for c = 0 to t.n - 1 do
    m.s0.(c) <- m.s0.(c) +. (w *. r0.(c));
    m.s1.(c) <- m.s1.(c) +. (w *. r1.(c))
  done;
  m.w <- before +. w;
  (m, before, scale (1. /. m.w) m.s0, scale (1. /. m.w) m.s1)

let mean_query t f id position p w r0 r1 =
  let m, before, a0, a1 = accumulate t id p w r0 r1 in
  let a0, a1 = f position a0 a1 in
  let a = match p with Game.P0 -> a0 | P1 -> a1 in
  let v =
    Array.init t.n (fun c -> ((m.w *. a.(c)) -. (before *. m.last.(c))) /. w)
  in
  m.last <- a;
  match p with Game.P0 -> (v, a1) | P1 -> (a0, v)

let solved_query t id position p w r0 r1 =
  let _, _, a0, a1 = accumulate t id p w r0 r1 in
  (Option.get t.solver) position a0 a1 r0 r1

let rec walk t mode record node r0 r1 =
  let n = t.n in
  let v0, v1 =
    match node with
    | Folded { board; payoff; _ } ->
        let m = match board with None -> t.round1 | Some b -> t.boards.(b) in
        (times payoff m r1, times_t (-.payoff) m r0)
    | Showdown { board; stake; _ } ->
        let m = t.wins.(board) in
        (times stake m r1, times_t (-.stake) m r0)
    | Leaf { id; position; _ } -> (
        t.leaf_calls <- t.leaf_calls + 1;
        let f = Option.get t.leaf in
        match (mode, t.query) with
        | Train (p, w), Mean -> mean_query t f id position p w r0 r1
        | Train (p, w), Solved -> solved_query t id position p w r0 r1
        | _ -> f position r0 r1)
    | Chance { boards; _ } ->
        let v0 = Array.make n 0. and v1 = Array.make n 0. in
        Array.iter
          (fun child ->
            let a, b = walk t mode record child r0 r1 in
            add_into v0 a;
            add_into v1 b)
          boards;
        (v0, v1)
    | Decision { id; player; children; _ } -> (
        let k = Array.length children in
        let sigma = policy t mode id k in
        let own = match player with Game.P0 -> r0 | P1 -> r1 in
        let results =
          Array.mapi
            (fun a child ->
              let r = Array.make n 0. in
              for c = 0 to n - 1 do
                r.(c) <- own.(c) *. sigma.((c * k) + a)
              done;
              match player with
              | Game.P0 -> walk t mode record child r r1
              | P1 -> walk t mode record child r0 r)
            children
        in
        let pick first =
          Array.map (fun (x, y) -> if first then x else y) results
        in
        let mine = pick (player = Game.P0) and theirs = pick (player = P1) in
        let vo = Array.make n 0. in
        Array.iter (add_into vo) theirs;
        let best = match mode with View (Best p) -> p = player | _ -> false in
        let vq = Array.make n 0. in
        for c = 0 to n - 1 do
          let s = ref (if best then Float.neg_infinity else 0.) in
          for a = 0 to k - 1 do
            let v = mine.(a).(c) in
            if best then s := Float.max !s v
            else s := !s +. (sigma.((c * k) + a) *. v)
          done;
          vq.(c) <- !s
        done;
        (match mode with
        | Train (p, w) when p = player ->
            let reg = t.regret.(id) and sum = t.sum.(id) in
            for c = 0 to n - 1 do
              for a = 0 to k - 1 do
                let i = (c * k) + a in
                reg.(i) <- Float.max 0. (reg.(i) +. mine.(a).(c) -. vq.(c));
                sum.(i) <- sum.(i) +. (w *. own.(c) *. sigma.(i))
              done
            done
        | _ -> ());
        match player with Game.P0 -> (vq, vo) | P1 -> (vo, vq))
  in
  Option.iter (fun f -> f node { r0; r1; v0; v1 }) record;
  (v0, v1)

let root_ranges t mode =
  match t.root with
  | Ranges (r0, r1) -> (r0, r1)
  | Gadget { player; range; _ } -> (
      let g =
        match mode with
        | Train _ -> normalize t.gadget_regret t.n 2
        | View _ -> normalize t.gadget_sum t.n 2
      in
      let follow = Array.init t.n (fun c -> g.((2 * c) + 1)) in
      match player with Game.P0 -> (range, follow) | P1 -> (follow, range))

let iterate t =
  let w = float_of_int (t.iterations + 1) in
  List.iter
    (fun p ->
      let mode = Train (p, w) in
      let r0, r1 = root_ranges t mode in
      let sums = t.cfv.(match p with Game.P0 -> 0 | P1 -> 1) in
      let record node (s : snapshot) =
        let id = Leduc_tree.id node in
        let v = match p with Game.P0 -> s.v0 | P1 -> s.v1 in
        let acc = sums.(id) in
        for c = 0 to t.n - 1 do
          acc.(c) <- acc.(c) +. (w *. v.(c))
        done
      in
      let v0, v1 = walk t mode (Some record) t.tree.root r0 r1 in
      match t.root with
      | Gadget { player; alternatives; _ } when p <> player ->
          let v = match p with Game.P0 -> v0 | P1 -> v1 in
          let g = normalize t.gadget_regret t.n 2 in
          for c = 0 to t.n - 1 do
            let vt = alternatives.(c) and vf = v.(c) in
            let value = (g.(2 * c) *. vt) +. (g.((2 * c) + 1) *. vf) in
            let rt = 2 * c and rf = (2 * c) + 1 in
            t.gadget_regret.(rt) <-
              Float.max 0. (t.gadget_regret.(rt) +. vt -. value);
            t.gadget_regret.(rf) <-
              Float.max 0. (t.gadget_regret.(rf) +. vf -. value);
            t.gadget_sum.(rt) <- t.gadget_sum.(rt) +. (w *. g.(rt));
            t.gadget_sum.(rf) <- t.gadget_sum.(rf) +. (w *. g.(rf))
          done
      | _ -> ())
    [ Game.P0; P1 ];
  t.weight <- t.weight +. w;
  t.iterations <- t.iterations + 1

let run t k =
  for _ = 1 to k do
    iterate t
  done

let iterations t = t.iterations
let leaf_calls t = t.leaf_calls
let tree t = t.tree

let values t view =
  let empty = { r0 = [||]; r1 = [||]; v0 = [||]; v1 = [||] } in
  let out = Array.make t.tree.size empty in
  let r0, r1 = root_ranges t (View view) in
  ignore
    (walk t (View view)
       (Some (fun node s -> out.(Leduc_tree.id node) <- s))
       t.tree.root r0 r1);
  out

let iterates t =
  let w = if t.weight > 0. then 1. /. t.weight else 0. in
  Array.mapi
    (fun id s ->
      { s with v0 = scale w t.cfv.(0).(id); v1 = scale w t.cfv.(1).(id) })
    (values t Average)

let dot r v =
  let s = ref 0. in
  Array.iteri (fun i x -> s := !s +. (x *. v.(i))) r;
  !s

let value t view p =
  let s = (values t view).(0) in
  match p with Game.P0 -> dot s.r0 s.v0 | P1 -> dot s.r1 s.v1

let exploitability t = (value t (Best P0) P0 +. value t (Best P1) P1) /. 2.

let strategy t id =
  match t.sum.(id) with
  | [||] -> invalid_arg "Lookahead.strategy: not a decision node"
  | sum -> normalize sum t.n (Array.length sum / t.n)

let add_rows deck position actions probs sigma =
  let k = Array.length actions in
  let names = Array.map Leduc_tree.action_name actions in
  let n = Array.length probs / k in
  let rec go c sigma =
    if c = n then sigma
    else
      go (c + 1)
        (Strategy.add
           (Leduc_tree.key deck position c)
           ~actions:names
           ~probs:(Array.sub probs (c * k) k)
           sigma)
  in
  go 0 sigma

let to_strategy t =
  Leduc_tree.fold
    (fun sigma -> function
      | Decision { id; position; actions; _ } ->
          add_rows t.tree.deck position actions
            (normalize t.sum.(id) t.n (Array.length actions))
            sigma
      | _ -> sigma)
    Strategy.empty t.tree.root

let best t = ((values t (Best P0)).(0).v0, (values t (Best P1)).(0).v1)

let exact ~iterations deck position r0 r1 =
  let t = create (Leduc_tree.build deck position) (Ranges (r0, r1)) in
  run t iterations;
  best t

let restart t =
  Array.iter (fun a -> Array.fill a 0 (Array.length a) 0.) t.sum;
  Array.fill t.gadget_sum 0 (2 * t.n) 0.;
  Array.iter (Array.iter (fun a -> Array.fill a 0 t.n 0.)) t.cfv;
  t.weight <- 0.;
  t.iterations <- 0

let evaluate t r0 r1 = walk t (View Average) None t.tree.root r0 r1

let solver ~iterations deck position r0 r1 =
  let t = create (Leduc_tree.build deck position) (Ranges (r0, r1)) in
  run t iterations;
  evaluate t

let lift floor r =
  let m = Array.fold_left ( +. ) 0. r /. float_of_int (Array.length r) in
  Array.map (fun x -> x +. (floor *. m)) r

let on_policy ?(floor = 0.) ~iterations deck position r0 r1 =
  if not (floor >= 0.) then invalid_arg "Lookahead.on_policy: floor";
  solver ~iterations deck position (lift floor r0) (lift floor r1) r0 r1

let recycled ~growth solver () =
  if not (growth >= 1.) then invalid_arg "Lookahead.recycled: growth";
  let cache = Hashtbl.create 16 in
  fun position r0 r1 ->
    let calls, next, e =
      match Hashtbl.find_opt cache position with
      | Some (calls, next, e) when calls + 1 < next -> (calls + 1, next, e)
      | Some (calls, _, _) ->
          let c = calls + 1 in
          ( c,
            max (c + 1) (int_of_float (Float.ceil (float c *. growth))),
            solver position r0 r1 )
      | None -> (1, 2, solver position r0 r1)
    in
    Hashtbl.replace cache position (calls, next, e);
    e

let cached ~keep ~iterations deck finish =
  let solvers = Hashtbl.create 16 in
  fun position r0 r1 ->
    let t =
      match Hashtbl.find_opt solvers position with
      | Some t ->
          t.root <- Ranges (r0, r1);
          if not keep then restart t;
          t
      | None ->
          let t = create (Leduc_tree.build deck position) (Ranges (r0, r1)) in
          Hashtbl.add solvers position t;
          t
    in
    run t iterations;
    finish t

let warm ?(keep = false) ~iterations deck () =
  cached ~keep ~iterations deck best

let warm_solver ~iterations deck () =
  cached ~keep:false ~iterations deck evaluate
