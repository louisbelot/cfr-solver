open Cfr_solver

let boards =
  let classical =
    [
      Phantom.grid ~rows:1 ~cols:5 ~k:3;
      Phantom.grid ~rows:2 ~cols:3 ~k:2;
      Phantom.grid ~rows:2 ~cols:3 ~k:3;
      Phantom.grid ~rows:2 ~cols:2 ~k:2;
    ]
  in
  classical @ List.map Phantom.abrupt classical

let small = Phantom.grid ~rows:2 ~cols:3 ~k:2

let lines () =
  Alcotest.(check int) "3x3 lines" 8 (Array.length Phantom.standard.lines);
  Alcotest.(check int)
    "1x5 runs of 3" 3
    (Array.length (Phantom.grid ~rows:1 ~cols:5 ~k:3).lines);
  Alcotest.(check int)
    "2x3 pairs" 11
    (Array.length (Phantom.grid ~rows:2 ~cols:3 ~k:2).lines)

let follow b moves =
  List.fold_left
    (fun st c ->
      match Phantom.play b st c with
      | Phantom.Next st' -> st'
      | Over _ -> Alcotest.fail "game ended early")
    Phantom.root moves

let rules () =
  let b = Phantom.standard in
  let st = follow b [ 4; 4 ] in
  Alcotest.(check int) "failed move keeps the turn" 1 (Phantom.mover st);
  Alcotest.(check string)
    "p1 learns the cell" "P1 4x"
    (Phantom.describe b (Phantom.key st));
  Alcotest.(check (list int))
    "4 is no longer legal for p1" [ 0; 1; 2; 3; 5; 6; 7; 8 ]
    (Phantom.cells (Phantom.legal b st));
  let st = follow b [ 4; 4; 0; 0; 8 ] in
  Alcotest.(check string)
    "p0 sees only its own attempts" "P0 4 0x 8"
    (Phantom.describe b (Phantom.key (follow b [ 4; 4; 0; 0; 8; 3 ])));
  Alcotest.(check int) "p1 to move" 1 (Phantom.mover st)

let abrupt_rules () =
  let b = Phantom.abrupt Phantom.standard in
  let st = follow b [ 4; 4 ] in
  Alcotest.(check int) "failed move passes the turn" 0 (Phantom.mover st);
  Alcotest.(check string)
    "p0 does not see the failure" "P0 4"
    (Phantom.describe b (Phantom.key st));
  Alcotest.(check string)
    "p1 keeps it" "P1 4x 0"
    (Phantom.describe b (Phantom.key (follow b [ 4; 4; 8; 0; 1 ])))

let line_ends_game () =
  let b = Phantom.standard in
  match Phantom.play b (follow b [ 0; 3; 1; 4 ]) 2 with
  | Phantom.Over u -> Alcotest.(check (float 0.)) "p0 wins" 1. u
  | Next _ -> Alcotest.fail "top row should end the game"

let draw () =
  let b = Phantom.standard in
  match Phantom.play b (follow b [ 0; 1; 2; 4; 3; 5; 7; 6 ]) 8 with
  | Phantom.Over u -> Alcotest.(check (float 0.)) "full board" 0. u
  | Next _ -> Alcotest.fail "full board should end the game"

let tree_sizes () =
  List.iter
    (fun (b : Phantom.board) ->
      let s = Phantom.sizes b in
      let (module G : Game.S) = Phantom.game b in
      let module C = Game_check.Make (G) in
      let k = C.check () in
      Alcotest.(check int) (b.name ^ " histories") k.histories s.histories;
      Alcotest.(check int) (b.name ^ " terminals") k.terminals s.terminals;
      let tree = Tree.build (Phantom.game b) in
      let count p f =
        Array.fold_left
          (fun n (i : Tree.infoset) -> if i.player = p then n + f i else n)
          0 tree.infosets
      in
      List.iteri
        (fun j p ->
          Alcotest.(check int)
            (Printf.sprintf "%s infosets p%d" b.name j)
            (count p (fun _ -> 1))
            s.infosets.(j);
          Alcotest.(check int)
            (Printf.sprintf "%s pairs p%d" b.name j)
            (count p (fun i -> Array.length i.actions))
            s.pairs.(j))
        [ Game.P0; P1 ])
    boards

let standard_sizes () =
  let s = Phantom.sizes Phantom.standard in
  Alcotest.(check int) "histories" 19_934_533_171 s.histories;
  Alcotest.(check int) "terminals" 9_829_101_024 s.terminals;
  Alcotest.(check (array int)) "infosets" [| 3_683_314; 2_307_355 |] s.infosets;
  Alcotest.(check (array int)) "pairs" [| 6_384_801; 5_772_465 |] s.pairs

let solved b n =
  let (module G : Game.S) = Phantom.game b in
  let module S = Cfr.Make (G) in
  let s = S.create ~algorithm:Cfr.dcfr () in
  S.run s n;
  ((module G : Game.S), S.average_strategy s)

let best_response_matches () =
  List.iter
    (fun (b : Phantom.board) ->
      let (module G : Game.S), s = solved b 20 in
      let module B = Best_response.Make (G) in
      let uniform = Strategy.empty in
      List.iter
        (fun (label, strat) ->
          Alcotest.(check (float 1e-9))
            (Printf.sprintf "%s nash conv, %s" b.name label)
            (B.nash_conv strat)
            (Phantom.nash_conv b (Phantom.of_strategy b strat)))
        [ ("uniform", uniform); ("dcfr 20", s) ])
    boards

let parallel_matches () =
  let b = Phantom.grid ~rows:3 ~cols:3 ~k:2 in
  let pi _ n =
    Array.init n (fun a ->
        float_of_int (a + 1) /. float_of_int (n * (n + 1) / 2))
  in
  List.iter
    (fun p ->
      Alcotest.(check (float 1e-12))
        (Printf.sprintf "p%d" p)
        (Phantom.best_response b pi p)
        (Phantom.best_response ~domains:4 b pi p))
    [ 0; 1 ]

let equilibrium () =
  let _, s = solved small 2000 in
  let pi = Phantom.of_strategy small s in
  let nc = Phantom.nash_conv small pi in
  if nc > 1e-3 then Alcotest.failf "dcfr nash conv %g" nc;
  let v0 = Phantom.best_response small pi 0
  and v1 = Phantom.best_response small pi 1 in
  if v0 < -.v1 -. 1e-12 then Alcotest.fail "best responses below the value"

let mccfr_converges sampling () =
  let b = Phantom.grid ~rows:2 ~cols:3 ~k:3 in
  let t = Phantom_mccfr.create ~seed:7 b sampling in
  let start = Phantom.exploitability b (Phantom_mccfr.average t) in
  Phantom_mccfr.run t 20_000;
  let e = Phantom.exploitability b (Phantom_mccfr.average t) in
  if not (e < start /. 10.) then
    Alcotest.failf "%s: exploitability %g from %g"
      (Phantom_mccfr.sampling_name sampling)
      e start

let abstractions () =
  let b = Phantom.standard in
  let k moves = Phantom.key (follow b moves) in
  let fails_01 = k [ 0; 8; 1; 0; 1; 5; 3 ]
  and fails_10 = k [ 0; 8; 1; 1; 0; 5; 3 ]
  and early = k [ 0; 0; 8; 1; 5; 3 ]
  and late = k [ 0; 8; 1; 0; 5; 3 ]
  and hits_58 = k [ 0; 5; 1; 8; 3 ]
  and hits_85 = k [ 0; 8; 1; 5; 3 ] in
  let same a x y = Phantom.abstract b a x = Phantom.abstract b a y in
  List.iter
    (fun (a, x, y, expected) ->
      Alcotest.(check bool)
        (Printf.sprintf "%s: %s / %s"
           (Phantom.abstraction_name a)
           (Phantom.describe b x) (Phantom.describe b y))
        expected (same a x y))
    [
      (Phantom.Perfect, fails_01, fails_10, false);
      (Fosf, fails_01, fails_10, true);
      (Fosf, early, late, false);
      (Foi, early, late, true);
      (Foi, hits_58, hits_85, false);
      (Fos, hits_58, hits_85, true);
      (Fos, early, late, true);
      (Foe, early, late, true);
      (Foe, hits_58, hits_85, true);
      (Foe, fails_01, early, false);
    ]

let abstract_sizes () =
  let b = Phantom.standard in
  let s = Phantom.sizes b in
  Alcotest.(check (pair int int))
    "perfect"
    (s.infosets.(0) + s.infosets.(1), s.pairs.(0) + s.pairs.(1))
    (Phantom.abstract_sizes b Perfect);
  List.iter
    (fun (a, expected) ->
      Alcotest.(check (pair int int))
        (Phantom.abstraction_name a)
        expected
        (Phantom.abstract_sizes b a))
    [
      (Phantom.Fosf, (2_976_593, 6_664_770));
      (Foi, (513_077, 1_180_938));
      (Fos, (60_619, 175_136));
      (Foe, (12_389, 47_946));
    ]

let well_formed () =
  let b = Phantom.grid ~rows:2 ~cols:3 ~k:3 in
  let t =
    Phantom_mccfr.create ~seed:3 ~abstraction:Fosf b
      (Phantom_mccfr.Outcome { epsilon = 0.6 })
  in
  let start = Phantom.exploitability b (Phantom_mccfr.average t) in
  Phantom_mccfr.run t 20_000;
  let e = Phantom.exploitability b (Phantom_mccfr.average t) in
  if not (e < start /. 10.) then
    Alcotest.failf "fosf: exploitability %g from %g" e start

let tests =
  [
    Alcotest.test_case "line masks" `Quick lines;
    Alcotest.test_case "failed moves" `Quick rules;
    Alcotest.test_case "abrupt failures" `Quick abrupt_rules;
    Alcotest.test_case "a line ends the game" `Quick line_ends_game;
    Alcotest.test_case "full board draws" `Quick draw;
    Alcotest.test_case "sizes match the tree" `Quick tree_sizes;
    Alcotest.test_case "3x3 sizes" `Quick standard_sizes;
    Alcotest.test_case "best response matches" `Quick best_response_matches;
    Alcotest.test_case "parallel best response" `Quick parallel_matches;
    Alcotest.test_case "dcfr equilibrium" `Quick equilibrium;
    Alcotest.test_case "outcome sampling" `Quick
      (mccfr_converges (Phantom_mccfr.Outcome { epsilon = 0.6 }));
    Alcotest.test_case "external sampling" `Quick
      (mccfr_converges Phantom_mccfr.External);
    Alcotest.test_case "abstract keys" `Quick abstractions;
    Alcotest.test_case "abstract sizes" `Quick abstract_sizes;
    Alcotest.test_case "fosf converges" `Quick well_formed;
  ]
