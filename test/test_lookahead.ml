open Cfr_solver

let five = { Leduc.ranks = 5; suits = 2 }

module Five = (val Leduc.game five)
module B3 = Best_response.Make (Leduc)
module B5 = Best_response.Make (Five)
module E3 = Eval.Make (Leduc)
module E5 = Eval.Make (Five)

let solve deck iterations =
  let tree = Leduc_tree.build deck Leduc_tree.start in
  let deal = Leduc_tree.deal deck in
  let t = Lookahead.create tree (Ranges (deal, deal)) in
  Lookahead.run t iterations;
  t

let sorted l = List.sort compare l

let same_infosets () =
  let check deck infosets =
    let keys =
      List.map fst (Strategy.bindings (Lookahead.to_strategy (solve deck 0)))
    in
    Alcotest.(check (list string)) "keys" (sorted infosets) (sorted keys)
  in
  check Leduc.standard (List.map fst (E3.infosets P0 @ E3.infosets P1));
  check five (List.map fst (E5.infosets P0 @ E5.infosets P1))

let chance_sums () =
  List.iter
    (fun deck ->
      let p = Leduc_tree.deal deck in
      let total board =
        let w = Leduc_tree.pairs deck board in
        let s = ref 0. in
        Array.iteri
          (fun c0 row ->
            Array.iteri (fun c1 x -> s := !s +. (p.(c0) *. p.(c1) *. x)) row)
          w;
        !s
      in
      Alcotest.(check (float 1e-12)) "hands" 1. (total None);
      let boards =
        List.init deck.Leduc.ranks (fun b -> total (Some b))
        |> List.fold_left ( +. ) 0.
      in
      Alcotest.(check (float 1e-12)) "boards" 1. boards)
    [ Leduc.standard; five; { ranks = 4; suits = 3 } ]

let leduc_value () =
  let t = solve Leduc.standard 2000 in
  Alcotest.(check (float 1e-3))
    "value" (-0.085606)
    (Lookahead.value t Average P0);
  let e = Lookahead.exploitability t in
  if e > 1e-3 then Alcotest.failf "exploitability %g" e

let matches_history_br () =
  List.iter
    (fun iterations ->
      let t = solve Leduc.standard iterations in
      Alcotest.(check (float 1e-9))
        "leduc"
        (B3.exploitability (Lookahead.to_strategy t))
        (Lookahead.exploitability t);
      let t = solve five iterations in
      Alcotest.(check (float 1e-9))
        "five ranks"
        (B5.exploitability (Lookahead.to_strategy t))
        (Lookahead.exploitability t))
    [ 1; 7; 60 ]

let matches_history_value () =
  let t = solve five 40 in
  Alcotest.(check (float 1e-9))
    "value"
    (E5.expected_value (Lookahead.to_strategy t))
    (Lookahead.value t Average P0)

let exact_leaves () =
  let deck = Leduc.standard in
  let full = solve deck 2000 in
  let s = Lookahead.values full Average in
  let checked =
    Leduc_tree.fold
      (fun k -> function
        | Chance { boards; _ } ->
            Array.fold_left
              (fun k -> function
                | Leduc_tree.Decision { id; position; _ } ->
                    let x = s.(id) in
                    let v0, v1 =
                      Lookahead.exact ~iterations:1000 deck position x.r0 x.r1
                    in
                    Alcotest.(check (float 2e-4))
                      (Leduc_tree.name position) (Lookahead.dot x.r0 x.v0)
                      (Lookahead.dot x.r0 v0);
                    let gap = Lookahead.dot x.r0 v0 +. Lookahead.dot x.r1 v1 in
                    if gap < -1e-12 || gap > 1e-3 then
                      Alcotest.failf "best responses sum to %g" gap;
                    k + 1
                | _ -> k)
              k boards
        | _ -> k)
      0 (Lookahead.tree full).root
  in
  Alcotest.(check int) "subgames" 15 checked

let leaf_calls () =
  let deck = Leduc.standard in
  let tree = Leduc_tree.build ~limit:true deck Leduc_tree.start in
  let deal = Leduc_tree.deal deck in
  let t =
    Lookahead.create
      ~leaf:(Lookahead.exact ~iterations:10 deck)
      tree
      (Ranges (deal, deal))
  in
  Lookahead.run t 20;
  Alcotest.(check int) "calls" (20 * 2 * 5 * 3) (Lookahead.leaf_calls t)

let leaf_needed () =
  let tree = Leduc_tree.build ~limit:true Leduc.standard Leduc_tree.start in
  let deal = Leduc_tree.deal Leduc.standard in
  Alcotest.check_raises "no leaf"
    (Invalid_argument
       "Lookahead.create: depth-limited tree needs a leaf function") (fun () ->
      ignore (Lookahead.create tree (Ranges (deal, deal))))

let gadget_follows_when_alternatives_low () =
  let deck = Leduc.standard in
  let blueprint = solve deck 500 in
  let s = Lookahead.values blueprint (Best P1) in
  let tree = Lookahead.tree blueprint in
  let child =
    match tree.root with
    | Decision { children; _ } -> children.(0)
    | _ -> assert false
  in
  let pos =
    match child with Decision { position; _ } -> position | _ -> assert false
  in
  let snap = s.(Leduc_tree.id child) in
  let t =
    Lookahead.create
      (Leduc_tree.build deck pos)
      (Gadget { player = P0; range = snap.r0; alternatives = snap.v1 })
  in
  Lookahead.run t 1000;
  let resolved = (Lookahead.values t (Best P1)).(0) in
  Array.iteri
    (fun c alt ->
      if resolved.v1.(c) > alt +. 0.02 then
        Alcotest.failf "hand %d: %g over %g" c resolved.v1.(c) alt)
    snap.v1

let linear deck (position : Leduc_tree.position) r0 r1 =
  let m = Leduc_tree.wins deck (Option.get position.board)
  and s = Leduc_tree.stake position in
  let n = Array.length r0 in
  let v0 = Array.make n 0. and v1 = Array.make n 0. in
  for i = 0 to n - 1 do
    for j = 0 to n - 1 do
      v0.(i) <- v0.(i) +. (s *. m.(i).(j) *. r1.(j));
      v1.(j) <- v1.(j) -. (s *. m.(i).(j) *. r0.(i))
    done
  done;
  (v0, v1)

let mean_query_is_exact_on_linear_leaves () =
  let deck = Leduc.standard in
  let tree = Leduc_tree.build ~limit:true deck Leduc_tree.start in
  let deal = Leduc_tree.deal deck in
  let run query =
    let t =
      Lookahead.create ~leaf:(linear deck) ~query tree (Ranges (deal, deal))
    in
    Lookahead.run t 50;
    t
  in
  let a = run Current and b = run Mean in
  Alcotest.(check int) "calls" (Lookahead.leaf_calls a) (Lookahead.leaf_calls b);
  Alcotest.(check (float 1e-9))
    "exploitability"
    (Lookahead.exploitability a)
    (Lookahead.exploitability b);
  Alcotest.(check (array (float 1e-9)))
    "root" (Lookahead.strategy a 0) (Lookahead.strategy b 0)

let mean_query_differs_on_solved_leaves () =
  let deck = Leduc.standard in
  let tree = Leduc_tree.build ~limit:true deck Leduc_tree.start in
  let deal = Leduc_tree.deal deck in
  let run query =
    let t =
      Lookahead.create
        ~leaf:(Lookahead.exact ~iterations:20 deck)
        ~query tree
        (Ranges (deal, deal))
    in
    Lookahead.run t 10;
    Lookahead.strategy t 0
  in
  let a = run Current and b = run Mean in
  if Array.for_all2 (fun x y -> Float.abs (x -. y) < 1e-6) a b then
    Alcotest.fail "same root strategy"

let position = { Leduc_tree.first = [ Raise; Call ]; board = Some 2; bets = [] }
let r0 = [| 0.1; 0.3; 0.25 |]
let r1 = [| 0.2; 0.05; 0.3 |]

let warm_keep_is_one_long_solve () =
  let deck = Leduc.standard in
  let leaf = Lookahead.warm ~keep:true ~iterations:25 deck () in
  for _ = 1 to 7 do
    ignore (leaf position r0 r1)
  done;
  let v0, v1 = leaf position r0 r1 in
  let e0, e1 = Lookahead.exact ~iterations:200 deck position r0 r1 in
  Alcotest.(check (array (float 0.))) "v0" e0 v0;
  Alcotest.(check (array (float 0.))) "v1" e1 v1

let warm_restart_converges () =
  let deck = Leduc.standard in
  let gap (v0, v1) = Lookahead.dot r0 v0 +. Lookahead.dot r1 v1 in
  let leaf = Lookahead.warm ~iterations:20 deck () in
  for _ = 1 to 50 do
    ignore (leaf position r0 r1)
  done;
  let warm = gap (leaf position r0 r1)
  and fresh = gap (Lookahead.exact ~iterations:20 deck position r0 r1) in
  if not (warm >= 0. && warm < fresh) then
    Alcotest.failf "warm %g, fresh %g" warm fresh

let tests =
  [
    Alcotest.test_case "same infosets as the history game" `Quick same_infosets;
    Alcotest.test_case "chance weights sum to one" `Quick chance_sums;
    Alcotest.test_case "leduc value" `Quick leduc_value;
    Alcotest.test_case "br matches the history game" `Quick matches_history_br;
    Alcotest.test_case "value matches the history game" `Quick
      matches_history_value;
    Alcotest.test_case "exact leaves match the full solve" `Quick exact_leaves;
    Alcotest.test_case "one leaf call per leaf and pass" `Quick leaf_calls;
    Alcotest.test_case "limit needs a leaf" `Quick leaf_needed;
    Alcotest.test_case "safe gadget bound" `Quick
      gadget_follows_when_alternatives_low;
    Alcotest.test_case "mean queries exact on linear leaves" `Quick
      mean_query_is_exact_on_linear_leaves;
    Alcotest.test_case "mean queries change solved leaves" `Quick
      mean_query_differs_on_solved_leaves;
    Alcotest.test_case "kept warm leaf is one long solve" `Quick
      warm_keep_is_one_long_solve;
    Alcotest.test_case "restarted warm leaf converges" `Quick
      warm_restart_converges;
  ]
