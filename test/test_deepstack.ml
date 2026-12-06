open Cfr_solver

let deck = Leduc.standard
let position = { Leduc_tree.first = [ Raise; Call ]; board = Some 1; bets = [] }

let ranges_sum_to_one () =
  let rng = Rng.make 4 in
  for board = 0 to 4 do
    let r = Value_net.range rng { ranks = 5; suits = 2 } board in
    Alcotest.(check int) "size" 5 (Array.length r);
    Alcotest.(check (float 1e-12)) "mass" 1. (Array.fold_left ( +. ) 0. r);
    Array.iter (fun x -> if x < 0. then Alcotest.fail "negative") r
  done

let same_data_any_domains () =
  let a = Value_net.generate ~domains:1 ~seed:7 ~iterations:20 deck 12
  and b = Value_net.generate ~domains:4 ~seed:7 ~iterations:20 deck 12 in
  Array.iter2
    (fun (x : Value_net.example) (y : Value_net.example) ->
      Alcotest.(check (array (float 0.))) "r0" x.r0 y.r0;
      Alcotest.(check (array (float 0.))) "v1" x.v1 y.v1)
    a b

let net_is_zero_sum_and_homogeneous () =
  let data = Value_net.generate ~seed:1 ~iterations:20 deck 8 in
  let net = Value_net.train ~steps:0 ~seed:2 deck data in
  let r0 = [| 0.2; 0.1; 0.03 |] and r1 = [| 0.05; 0.15; 0.12 |] in
  let v0, v1 = Value_net.predict net position r0 r1 in
  Alcotest.(check (float 1e-12))
    "zero sum" 0.
    (Lookahead.dot r0 v0 +. Lookahead.dot r1 v1);
  let w0, w1 = Value_net.predict net position r0 (Array.map (( *. ) 3.) r1) in
  Array.iteri
    (fun c x -> Alcotest.(check (float 1e-12)) "v0 scales" (3. *. x) w0.(c))
    v0;
  Array.iteri (fun c x -> Alcotest.(check (float 1e-12)) "v1 fixed" x w1.(c)) v1

let training_helps () =
  let data = Value_net.generate ~seed:1 ~iterations:50 deck 2000
  and held = Value_net.generate ~seed:9 ~iterations:50 deck 300 in
  let untrained = Value_net.train ~steps:0 ~seed:3 deck data
  and trained = Value_net.train ~steps:1500 ~seed:3 deck data in
  let before = Value_net.error untrained held
  and after = Value_net.error trained held in
  if not (after < 0.5 *. before) then
    Alcotest.failf "held-out error %g, untrained %g" after before

let infosets = 288

let full_depth_resolving () =
  let r = Deepstack.both deck ~iterations:300 in
  Alcotest.(check int) "infosets" infosets (Strategy.cardinal r.strategy);
  Alcotest.(check int) "no leaves" 0 r.leaf_calls;
  let e = Deepstack.exploitability deck r.strategy in
  if e > 5e-3 then Alcotest.failf "exploitability %g" e

let iterates_beat_average () =
  let e values =
    Deepstack.exploitability deck
      (Deepstack.both ~values deck ~iterations:300).strategy
  in
  let it = e Iterates and avg = e Average in
  if not (avg > 3. *. it) then Alcotest.failf "average %g, iterates %g" avg it

let depth_limited_improves () =
  let leaf () = Lookahead.exact ~iterations:30 deck in
  let run k = Deepstack.both ~leaf deck ~iterations:k in
  let a = run 30 and b = run 100 in
  Alcotest.(check int) "infosets" infosets (Strategy.cardinal b.strategy);
  if b.leaf_calls = 0 then Alcotest.fail "no leaf calls";
  let ea = Deepstack.exploitability deck a.strategy
  and eb = Deepstack.exploitability deck b.strategy in
  if not (eb < ea && eb < 0.08) then Alcotest.failf "30: %g, 100: %g" ea eb

let label_matches_sample () =
  let s = Value_net.situation deck (Rng.make 5) in
  let a = Value_net.sample ~iterations:30 deck (Rng.make 5)
  and b = (Value_net.label ~domains:2 ~iterations:30 deck [| s; s |]).(1) in
  Alcotest.(check (array (float 0.))) "v0" a.v0 b.v0;
  Alcotest.(check (array (float 0.))) "v1" a.v1 b.v1

let record_every_third () =
  let calls = ref 0 in
  let make () _ r0 r1 =
    incr calls;
    (Array.map (fun x -> 2. *. x) r1, Array.map (fun x -> -.x) r0)
  in
  let wrap, seen = Rebel.record ~every:3 make in
  let leaf = wrap () in
  let r0 = [| 0.1; 0.2; 0.3 |] in
  for i = 1 to 10 do
    let r1 =
      if i = 6 then [| 0.; 0.; 0. |] else [| 0.3; 0.; float_of_int i |]
    in
    let v0, _ = leaf position r0 r1 in
    Alcotest.(check (float 0.)) "passes through" (2. *. r1.(2)) v0.(2)
  done;
  r0.(0) <- 9.;
  let s = seen () in
  Alcotest.(check int) "underlying calls" 10 !calls;
  Alcotest.(check (list (float 0.)))
    "kept 3 and 9" [ 3.; 9. ]
    (Array.to_list (Array.map (fun (x : Value_net.situation) -> x.q1.(2)) s));
  Alcotest.(check (float 0.)) "copied" 0.1 s.(0).q0.(0)

let resolving_situations () =
  let leaf () = Lookahead.exact ~iterations:10 deck in
  let s = Rebel.situations ~every:50 deck ~iterations:20 leaf in
  if Array.length s < 20 then Alcotest.failf "%d situations" (Array.length s);
  Array.iter
    (fun (x : Value_net.situation) ->
      Alcotest.(check bool) "round 2" true (Option.is_some x.at.board);
      Alcotest.(check (list string))
        "no bets yet" []
        (List.map Leduc_tree.action_name x.at.bets))
    s

let tests =
  [
    Alcotest.test_case "random ranges" `Quick ranges_sum_to_one;
    Alcotest.test_case "data independent of domains" `Quick
      same_data_any_domains;
    Alcotest.test_case "net zero-sum and homogeneous" `Quick
      net_is_zero_sum_and_homogeneous;
    Alcotest.test_case "training lowers held-out error" `Quick training_helps;
    Alcotest.test_case "full-depth resolving" `Quick full_depth_resolving;
    Alcotest.test_case "iterate values beat average values" `Quick
      iterates_beat_average;
    Alcotest.test_case "depth-limited resolving improves" `Quick
      depth_limited_improves;
    Alcotest.test_case "label matches sample" `Quick label_matches_sample;
    Alcotest.test_case "record keeps every third call" `Quick record_every_third;
    Alcotest.test_case "situations from resolving" `Quick resolving_situations;
  ]
