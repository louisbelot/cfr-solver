open Cfr_solver

let flatten rows = Array.concat (List.map snd rows)
let delta after before = Array.map2 ( -. ) (flatten after) (flatten before)

let unbiased ?epsilon ?baseline ?(sweep = false) (module G : Pos.GAME) ~warmup
    ~samples () =
  let module P = Pos.Make (G) in
  let module X = Test_mccfr.Expected (G) in
  let t = P.create ~seed:3 ?epsilon ?baseline () in
  if sweep then P.sweep t;
  P.run t warmup;
  let sigma = P.current_strategy t in
  let r0, s1 = X.increments sigma P0 and r1, s0 = X.increments sigma P1 in
  let expected rows tables =
    Array.concat
      (List.map
         (fun (key, row) ->
           match List.find_map (fun tbl -> Hashtbl.find_opt tbl key) tables with
           | Some x -> x
           | None -> Array.make (Array.length row) 0.)
         rows)
  in
  let er = expected (P.regrets t) [ r0; r1 ]
  and es = expected (P.strategy_sums t) [ s0; s1 ] in
  let r = Stats.create (Array.length er)
  and s = Stats.create (Array.length es) in
  for _ = 1 to samples do
    let c = P.split t in
    P.traverse c;
    Stats.add r (delta (P.regrets c) (P.regrets t));
    Stats.add s (delta (P.strategy_sums c) (P.strategy_sums t))
  done;
  let check name stats expected =
    Array.iteri
      (fun k e ->
        let m = Stats.mean stats k and se = Stats.stderr stats k ~expected:e in
        if Float.abs (m -. e) > (5. *. se) +. 1e-9 then
          Alcotest.failf "%s slot %d: expected %.6f, sampled %.6f +- %.6f" name
            k e m se)
      expected
  in
  check "regret" r er;
  check "strategy sum" s es

let gaps ?epsilon ?weighting ?baseline ?(sweep = true) (module G : Pos.GAME) n =
  let module P = Pos.Make (G) in
  let module R = Reference_cfr.Make (G) in
  let t = P.create ?epsilon ?weighting ?baseline () in
  if sweep then P.sweep t
  else
    while P.covered t < P.states t do
      P.iterate t
    done;
  List.init n (fun _ ->
      let exact = R.value (P.current_strategy t) G.root in
      P.iterate t;
      Float.abs (P.estimate t -. exact))

let worst xs = List.fold_left Float.max 0. xs

let zero_variance ?epsilon ?weighting ?sweep game n () =
  let w =
    worst (gaps ?epsilon ?weighting ~baseline:Mccfr.Predictive ?sweep game n)
  in
  if w > 1e-9 then Alcotest.failf "root estimate off by %g" w

let learned_is_noisy () =
  let w = worst (gaps ~baseline:(Mccfr.Rate 0.5) (module Leduc) 50) in
  if w < 1e-3 then Alcotest.failf "learned baseline within %g of exact" w

let covered_by_sweep () =
  let module P = Pos.Make (Leduc) in
  let t = P.create () in
  P.iterate t;
  Alcotest.(check bool) "one pass is partial" true (P.covered t < P.states t);
  P.sweep t;
  Alcotest.(check int) "all states" (P.states t) (P.covered t)

let sweep_is_cfr () =
  let module P = Pos.Make (Leduc) in
  let module C = Cfr.Make (Leduc) in
  let t = P.create ~baseline:Mccfr.Predictive () and c = C.create () in
  P.sweep t;
  C.iterate c;
  P.sweep t;
  C.iterate c;
  List.iter2
    (fun (k, a) (k', b) ->
      Alcotest.(check string) "key" k k';
      Array.iteri
        (fun i x -> Alcotest.(check (float 1e-12)) (k ^ " regret") b.(i) x)
        a)
    (P.regrets t) (C.regrets c)

let converges () =
  let module P = Pos.Make (Leduc) in
  let module B = Best_response.Make (Leduc) in
  let t = P.create ~weighting:Cfr.Plus ~baseline:Mccfr.Predictive () in
  P.run t 100_000;
  let e = B.exploitability (P.average_strategy t) in
  if e > 0.02 then Alcotest.failf "exploitability %g after 100000" e

let leduc_shape () =
  let module P = Pos.Make (Leduc) in
  let t = P.create () in
  Alcotest.(check int)
    "histories"
    (Tree.size (Tree.build (module Leduc)).root)
    (P.histories t)

module Leaky = struct
  include Kuhn

  let public h =
    match node h with Game.Decision { infoset; _ } -> infoset | _ -> ""
end

let rejects_leaky () =
  let module P = Pos.Make (Leaky) in
  match P.create () with
  | _ -> Alcotest.fail "accepted a public key with private cards"
  | exception Invalid_argument _ -> ()

let rejects_epsilon () =
  let module P = Pos.Make (Kuhn) in
  List.iter
    (fun epsilon ->
      match P.create ~epsilon () with
      | _ -> Alcotest.failf "accepted epsilon %g" epsilon
      | exception Invalid_argument _ -> ())
    [ 0.; -0.5; 1.5 ]

let tests =
  [
    Alcotest.test_case "plain unbiased on kuhn" `Quick
      (unbiased (module Kuhn) ~warmup:20 ~samples:20_000);
    Alcotest.test_case "learned unbiased on kuhn" `Quick
      (unbiased ~baseline:(Mccfr.Rate 0.5)
         (module Kuhn)
         ~warmup:20 ~samples:20_000);
    Alcotest.test_case "plain unbiased on leduc" `Quick
      (unbiased (module Leduc) ~warmup:50 ~samples:5_000);
    Alcotest.test_case "learned unbiased on leduc" `Quick
      (unbiased ~baseline:(Mccfr.Rate 0.5)
         (module Leduc)
         ~warmup:50 ~samples:5_000);
    Alcotest.test_case "predictive unbiased on leduc" `Quick
      (unbiased ~baseline:Mccfr.Predictive
         (module Leduc)
         ~warmup:50 ~samples:5_000);
    Alcotest.test_case "zero variance on kuhn" `Quick
      (zero_variance (module Kuhn) 200);
    Alcotest.test_case "zero variance on leduc" `Quick
      (zero_variance (module Leduc) 200);
    Alcotest.test_case "zero variance with cfr+" `Quick
      (zero_variance ~weighting:Cfr.Plus (module Leduc) 200);
    Alcotest.test_case "zero variance with dcfr" `Quick
      (zero_variance ~weighting:Cfr.dcfr (module Leduc) 200);
    Alcotest.test_case "zero variance once covered" `Quick
      (zero_variance ~sweep:false (module Leduc) 200);
    Alcotest.test_case "on-policy public sampling unbiased" `Quick
      (unbiased ~epsilon:0.3 ~baseline:Mccfr.Predictive
         (module Leduc)
         ~warmup:50 ~samples:5_000);
    Alcotest.test_case "plain on-policy unbiased" `Quick
      (unbiased ~epsilon:0.3 (module Kuhn) ~warmup:20 ~samples:20_000);
    Alcotest.test_case "zero variance on-policy" `Quick
      (zero_variance ~epsilon:0.3 ~sweep:false (module Leduc) 200);
    Alcotest.test_case "covered by a sweep" `Quick covered_by_sweep;
    Alcotest.test_case "zero variance on liar's dice" `Quick
      (zero_variance
         (Liars_dice.observable { dice = 1; faces = 4; wild = true })
         50);
    Alcotest.test_case "learned is noisy" `Quick learned_is_noisy;
    Alcotest.test_case "sweep is cfr" `Quick sweep_is_cfr;
    Alcotest.test_case "converges on leduc" `Quick converges;
    Alcotest.test_case "every history once" `Quick leduc_shape;
    Alcotest.test_case "rejects leaky public keys" `Quick rejects_leaky;
    Alcotest.test_case "epsilon range" `Quick rejects_epsilon;
  ]
