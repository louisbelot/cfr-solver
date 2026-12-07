open Cfr_solver

let deck = Leduc.standard
let position = { Leduc_tree.first = [ Raise; Call ]; board = Some 1; bets = [] }
let draw rng n = Array.init n (fun _ -> 0.05 +. Rng.float rng)

let close a b =
  Array.iteri (fun c x -> Alcotest.(check (float 1e-9)) "value" x b.(c)) a

let matrix_reproduces_solution () =
  let s = Value_net.situation deck (Rng.make 3) in
  let e = Lookahead.solver ~iterations:50 deck s.at s.q0 s.q1 in
  let f = Solution_net.evaluator deck s.at (Solution_net.matrix deck s.at e) in
  let rng = Rng.make 11 in
  for _ = 1 to 5 do
    let r0 = draw rng 3 and r1 = draw rng 3 in
    let a0, a1 = e r0 r1 and b0, b1 = f r0 r1 in
    close a0 b0;
    close a1 b1
  done

let net_is_zero_sum_and_bilinear () =
  let data = Solution_net.generate ~seed:1 ~iterations:20 deck 8 in
  let net = Solution_net.train ~steps:0 ~seed:2 deck data in
  let e =
    Solution_net.solver net position [| 0.3; 0.5; 0.2 |] [| 0.6; 0.1; 0.3 |]
  in
  let r0 = [| 0.2; 0.1; 0.03 |] and r1 = [| 0.05; 0.15; 0.12 |] in
  let v0, v1 = e r0 r1 in
  Alcotest.(check (float 1e-12))
    "zero sum" 0.
    (Lookahead.dot r0 v0 +. Lookahead.dot r1 v1);
  let w0, w1 = e (Array.map (( *. ) 5.) r0) (Array.map (( *. ) 3.) r1) in
  Array.iteri
    (fun c x -> Alcotest.(check (float 1e-12)) "v0" (3. *. x) w0.(c))
    v0;
  Array.iteri
    (fun c x -> Alcotest.(check (float 1e-12)) "v1" (5. *. x) w1.(c))
    v1

let impossible_pairs_are_zero () =
  let data = Solution_net.generate ~seed:1 ~iterations:20 deck 4 in
  let net = Solution_net.train ~steps:0 ~seed:2 deck data in
  let u =
    Solution_net.payoffs net position [| 0.3; 0.5; 0.2 |] [| 0.6; 0.1; 0.3 |]
  in
  let board = Option.get position.board in
  Alcotest.(check (float 0.))
    "both hold the board rank" 0.
    u.((board * 3) + board);
  Alcotest.(check (array (float 0.)))
    "no mass" (Array.make 9 0.)
    (Solution_net.payoffs net position [| 0.; 0.; 0. |] [| 0.6; 0.1; 0.3 |])

let unreachable_pairs_train () =
  let board = Option.get position.board in
  let only = Array.init 3 (fun c -> if c = board then 1. else 0.) in
  let dead =
    Solution_net.solve ~iterations:10 deck
      { at = position; q0 = only; q1 = only }
  in
  let data =
    Array.append [| dead |]
      (Solution_net.generate ~seed:1 ~iterations:10 deck 4)
  in
  let net = Solution_net.train ~steps:50 ~batch:8 ~seed:2 deck data in
  Array.iter
    (fun x -> if Float.is_nan x then Alcotest.fail "nan")
    (Solution_net.payoffs net position [| 0.3; 0.5; 0.2 |] [| 0.6; 0.1; 0.3 |])

let same_data_any_domains () =
  let a = Solution_net.generate ~domains:1 ~seed:7 ~iterations:20 deck 10
  and b = Solution_net.generate ~domains:4 ~seed:7 ~iterations:20 deck 10 in
  Array.iter2
    (fun (x : Solution_net.example) (y : Solution_net.example) ->
      Alcotest.(check (array (float 0.))) "q0" x.q0 y.q0;
      Alcotest.(check (array (float 0.))) "u" x.u y.u)
    a b

let training_helps () =
  let data = Solution_net.generate ~seed:1 ~iterations:50 deck 1500
  and held = Solution_net.generate ~seed:9 ~iterations:50 deck 300 in
  let untrained = Solution_net.train ~steps:0 ~seed:3 deck data
  and trained = Solution_net.train ~steps:1500 ~seed:3 deck data in
  let before = Solution_net.error untrained held
  and after = Solution_net.error trained held in
  if not (after < 0.5 *. before) then
    Alcotest.failf "held-out error %g, untrained %g" after before

let probe_matches_search_queries () =
  let calls = ref 0 in
  let solver () pos q0 q1 =
    let e = Lookahead.solver ~iterations:30 deck pos q0 q1 in
    let f = Solution_net.evaluator deck pos (Solution_net.matrix deck pos e) in
    fun r0 r1 ->
      incr calls;
      let a0, a1 = e r0 r1 and b0, b1 = f r0 r1 in
      close a0 b0;
      close a1 b1;
      (a0, a1)
  in
  let leaf () = Lookahead.exact ~iterations:30 deck in
  ignore (Deepstack.both ~leaf ~solver ~query:Solved deck ~iterations:10);
  if !calls < 100 then Alcotest.failf "%d calls" !calls

let solved_situations_have_mass () =
  let data = Solution_net.generate ~seed:1 ~iterations:20 deck 50 in
  let net = Solution_net.train ~steps:200 ~seed:2 deck data in
  let s =
    Rebel.solved_situations ~every:20 deck ~iterations:20
      ~leaf:(fun () -> Solution_net.leaf net)
      (fun () -> Solution_net.solver net)
  in
  if Array.length s < 10 then Alcotest.failf "%d situations" (Array.length s);
  let mass r = Array.fold_left ( +. ) 0. r in
  Array.iter
    (fun (x : Value_net.situation) ->
      Alcotest.(check bool) "round 2" true (Option.is_some x.at.board);
      if not (mass x.q0 > 0. && mass x.q1 > 0.) then Alcotest.fail "empty range")
    s

let tests =
  [
    Alcotest.test_case "matrix reproduces the solution" `Quick
      matrix_reproduces_solution;
    Alcotest.test_case "net zero-sum and bilinear" `Quick
      net_is_zero_sum_and_bilinear;
    Alcotest.test_case "impossible pairs are zero" `Quick
      impossible_pairs_are_zero;
    Alcotest.test_case "unreachable pairs train" `Quick unreachable_pairs_train;
    Alcotest.test_case "data independent of domains" `Quick
      same_data_any_domains;
    Alcotest.test_case "training lowers held-out error" `Quick training_helps;
    Alcotest.test_case "probe matches search queries" `Quick
      probe_matches_search_queries;
    Alcotest.test_case "solved situations have mass" `Quick
      solved_situations_have_mass;
  ]
