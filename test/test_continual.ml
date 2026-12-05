open Cfr_solver

let cfr_plus = Continual.Full Cfr.Plus

let ev (module M : Pos.GAME) sigma =
  let rec go h =
    match M.node h with
    | Game.Terminal u -> u
    | Chance outcomes ->
        List.fold_left (fun v (q, h) -> v +. (q *. go h)) 0. outcomes
    | Decision { infoset; actions; _ } ->
        let pr = Strategy.probs sigma infoset ~n:(List.length actions) in
        List.fold_left
          (fun (v, i) (_, h) -> (v +. (pr.(i) *. go h), i + 1))
          (0., 0) actions
        |> fst
  in
  go M.root

module Check (G : Continual.GAME) = struct
  module C = Continual.Make (G)
  module B = Best_response.Make (G)

  let blueprint iterations =
    (Continual.solve ~seed:0 cfr_plus iterations (C.gadget Safe P1 C.initial))
      .sigma

  let terminate sigma keys choice =
    List.fold_left
      (fun s k ->
        Strategy.add k ~actions:[| "t"; "f" |]
          ~probs:(if choice k then [| 1.; 0. |] else [| 0.; 1. |])
          s)
      sigma keys

  let best_is_full_br () =
    let sigma = blueprint 50 in
    List.iter
      (fun o ->
        let v = (C.best o sigma C.initial.frontier).(0) in
        Alcotest.(check (float 1e-9)) "root br" (B.value o sigma) v)
      [ Game.P0; P1 ]

  let gadget_values () =
    let sigma = blueprint 200 in
    List.iter
      (fun p ->
        let o = Game.other p in
        List.iter
          (fun values ->
            List.iter
              (fun (s : C.state) ->
                let mass =
                  Array.fold_left (fun m e -> m +. e.C.reach) 0. s.frontier
                in
                Alcotest.(check (float 1e-12)) "normalized" 1. mass;
                let g = C.gadget Safe o s in
                let keys = List.map fst s.alternatives in
                let follow = ev g (terminate sigma keys (fun _ -> false)) in
                List.iter
                  (fun k ->
                    let quit = ev g (terminate sigma keys (String.equal k)) in
                    let gain = Game.sign o *. (quit -. follow) in
                    match values with
                    | Continual.Average ->
                        Alcotest.(check (float 1e-9)) "tie" 0. gain
                    | Best | Mixed _ ->
                        if gain < -1e-9 then
                          Alcotest.failf "%s: alternative below profile" k)
                  keys)
              (C.successors ~values p sigma C.initial))
          [ Continual.Average; Best; Mixed 1e-3 ])
      [ Game.P0; P1 ]

  let exploitability ?gadget ?values ?keep ?(seed = 0) solver iterations =
    let a = C.play ?gadget ?values ?keep ~seed solver ~iterations P0 in
    let b = C.play ?gadget ?values ?keep ~seed solver ~iterations P1 in
    (B.exploitability (Strategy.union a.strategy b.strategy), a, b)
end

module K = Check (Kuhn)
module L = Check (Leduc)

let safe_leduc () =
  let e, a, b = L.exploitability cfr_plus 1000 in
  if e > 1e-3 then Alcotest.failf "safe cr: %.6f" e;
  Alcotest.(check int) "p0 infosets" 144 (Strategy.cardinal a.strategy);
  Alcotest.(check int) "p1 infosets" 144 (Strategy.cardinal b.strategy);
  Alcotest.(check int) "resolves" 48 a.resolves

let average_plateau () =
  let e, _, _ = L.exploitability ~values:Average cfr_plus 1000 in
  if e < 0.03 then Alcotest.failf "average values: %.6f" e

let mixed_leduc () =
  let e, _, _ = L.exploitability ~values:(Mixed 1e-3) cfr_plus 1000 in
  if e > 1e-3 then Alcotest.failf "mixed values: %.6f" e

let unsafe_kuhn () =
  let safe, _, _ = K.exploitability cfr_plus 1000 in
  let unsafe, _, _ = K.exploitability ~gadget:Unsafe cfr_plus 1000 in
  if safe > 1e-3 then Alcotest.failf "safe: %.6f" safe;
  if unsafe < 0.1 then Alcotest.failf "unsafe: %.6f" unsafe

let pos = Continual.Public { baseline = Some Mccfr.Predictive; epsilon = 1. }

let seeded () =
  let e1, a, _ = K.exploitability ~seed:4 pos 300 in
  let e2, b, _ = K.exploitability ~seed:4 pos 300 in
  Alcotest.(check (float 0.)) "same seed" e1 e2;
  Alcotest.(check int) "touched" a.touched b.touched

let sampled_kuhn () =
  List.iter
    (fun keep ->
      let coarse, _, _ = K.exploitability ~keep pos 100 in
      let fine, _, _ = K.exploitability ~keep pos 3000 in
      if fine > 0.05 || fine > coarse /. 3. then
        Alcotest.failf "pos keep=%b: %.6f then %.6f" keep coarse fine)
    [ false; true ]

let warm_full () =
  let r = Continual.solve ~seed:0 pos 10 (K.C.gadget Safe P1 K.C.initial) in
  Alcotest.check_raises "full"
    (Invalid_argument "Continual.solve: warm full CFR") (fun () ->
      ignore
        (Continual.solve ?warm:r.table ~seed:0 cfr_plus 10
           (K.C.gadget Safe P1 K.C.initial)))

let transfer () =
  let module M = Mccfr.Make (Kuhn) in
  let a = M.create ~seed:2 Mccfr.outcome in
  M.run a 500;
  let b = M.create ~seed:9 Mccfr.outcome in
  Table.transfer ~src:(M.table a) ~dst:(M.table b);
  Alcotest.(check bool)
    "sums" true
    (M.strategy_sums a = M.strategy_sums b && M.regrets a = M.regrets b)

let tests =
  [
    Alcotest.test_case "best response values match on kuhn" `Quick
      K.best_is_full_br;
    Alcotest.test_case "best response values match on leduc" `Quick
      L.best_is_full_br;
    Alcotest.test_case "gadget alternatives on kuhn" `Quick K.gadget_values;
    Alcotest.test_case "gadget alternatives on leduc" `Quick L.gadget_values;
    Alcotest.test_case "safe resolving on leduc" `Quick safe_leduc;
    Alcotest.test_case "average values plateau on leduc" `Quick average_plateau;
    Alcotest.test_case "off-path best responses fix it" `Quick mixed_leduc;
    Alcotest.test_case "unsafe resolving is exploitable" `Quick unsafe_kuhn;
    Alcotest.test_case "seeded" `Quick seeded;
    Alcotest.test_case "sampled resolving on kuhn" `Quick sampled_kuhn;
    Alcotest.test_case "warm start needs a table" `Quick warm_full;
    Alcotest.test_case "table transfer" `Quick transfer;
  ]
