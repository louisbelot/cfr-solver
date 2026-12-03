open Cfr_solver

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

let tests =
  [
    Alcotest.test_case "line masks" `Quick lines;
    Alcotest.test_case "failed moves" `Quick rules;
    Alcotest.test_case "a line ends the game" `Quick line_ends_game;
    Alcotest.test_case "full board draws" `Quick draw;
  ]
