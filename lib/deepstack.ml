open Leduc_tree

type values = Average | Best | Iterates

let values_name = function
  | Average -> "average"
  | Best -> "best"
  | Iterates -> "iterates"

type result = { strategy : Strategy.t; resolves : int; leaf_calls : int }

let position_of = function
  | Decision { position; _ } | Leaf { position; _ } -> position
  | Chance _ | Folded _ | Showdown _ -> invalid_arg "Deepstack: not a state"

let play ?(values = Iterates) ?leaf ?solver ?query deck ~iterations us =
  let them = Game.other us in
  let ours (s : Lookahead.snapshot) =
    match us with Game.P0 -> s.r0 | P1 -> s.r1
  in
  let theirs (s : Lookahead.snapshot) =
    match us with Game.P0 -> s.v1 | P1 -> s.v0
  in
  let sigma = ref Strategy.empty and resolves = ref 0 and calls = ref 0 in
  let rec solve position root =
    let limit = Option.is_some leaf && Option.is_none position.board in
    let tree = Leduc_tree.build ~limit deck position in
    let t =
      Lookahead.create
        ?leaf:(Option.map (fun f -> f ()) leaf)
        ?solver:(Option.map (fun f -> f ()) solver)
        ?query tree root
    in
    Lookahead.run t iterations;
    let snaps =
      match values with
      | Best -> Lookahead.values t (Best them)
      | Average -> Lookahead.values t Average
      | Iterates -> Lookahead.iterates t
    in
    incr resolves;
    calls := !calls + Lookahead.leaf_calls t;
    let next node =
      let s = snaps.(Leduc_tree.id node) in
      let range = ours s in
      if Array.exists (fun x -> x > 0.) range then
        solve (position_of node)
          (Gadget { player = us; range; alternatives = theirs s })
    in
    let rec descend node =
      match node with
      | Decision { player; children; _ } when player = them ->
          Array.iter descend children
      | Decision _ -> next node
      | Chance { boards; _ } -> Array.iter next boards
      | Leaf _ | Folded _ | Showdown _ -> ()
    in
    match tree.root with
    | Decision { id; player; position; actions; children } when player = us ->
        sigma :=
          Lookahead.add_rows deck position actions (Lookahead.strategy t id)
            !sigma;
        Array.iter descend children
    | root -> descend root
  in
  let deal = Leduc_tree.deal deck in
  solve Leduc_tree.start (Ranges (deal, deal));
  { strategy = !sigma; resolves = !resolves; leaf_calls = !calls }

let exploitability deck sigma =
  let module G = (val Leduc.game deck) in
  let module B = Best_response.Make (G) in
  B.exploitability sigma

let both ?values ?leaf ?solver ?query deck ~iterations =
  let a = play ?values ?leaf ?solver ?query deck ~iterations P0
  and b = play ?values ?leaf ?solver ?query deck ~iterations P1 in
  {
    strategy = Strategy.union a.strategy b.strategy;
    resolves = a.resolves + b.resolves;
    leaf_calls = a.leaf_calls + b.leaf_calls;
  }
