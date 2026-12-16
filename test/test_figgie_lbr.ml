open Cfr_solver
open Figgie
module L = Figgie_lbr

let rules =
  Figgie_abs.
    { players = 4; rounds = 3; pace = Events; abstraction = Figgie_abs.coarse }

let uniform _ n = Array.make n (1. /. float_of_int n)
let only label _ n = Array.init n (fun i -> if i = label then 1. else 0.)

let random_table rng =
  let deck, hands = deal rng ~players:4 in
  let g = create deck hands in
  for _ = 1 to Rng.int rng 12 do
    let p = Rng.int rng 4 and s = suits.(Rng.int rng 4) in
    let px = 1 + Rng.int rng 30 in
    ignore
      (act g p
         (match Rng.int rng 4 with
         | 0 -> Bid (s, px)
         | 1 -> Offer (s, px)
         | 2 -> Buy s
         | _ -> Sell s))
  done;
  g

let candidates_legal () =
  let rng = Rng.make 1 in
  for _ = 1 to 300 do
    let g = random_table rng in
    let me = Rng.int rng 4 in
    Array.iter
      (fun a ->
        let t = copy g in
        Alcotest.(check bool) "accepted" true (act t me a <> Rejected);
        match a with
        | Bid (s, _) | Offer (s, _) -> (
            match act (copy g) me a with
            | Rested -> ()
            | _ -> Alcotest.failf "quote in %c trades" (letter s))
        | _ -> ())
      (L.candidates L.default.grid g me ~close:false);
    Array.iter
      (function
        | Bid _ | Offer _ -> Alcotest.fail "quote in the closing turn" | _ -> ())
      (L.candidates L.default.grid g me ~close:true)
  done

let proposals_fit () =
  let rng = Rng.make 2 in
  let dealt = [| 5; 2; 2; 1 |] in
  let post = posterior dealt in
  let hits = Array.make 12 0 and n = 6000 in
  for _ = 1 to n do
    let deck, h = L.propose rng ~players:4 ~me:1 dealt post in
    Alcotest.(check (array int)) "own hand" dealt h.(1);
    Array.iter
      (fun x -> Alcotest.(check int) "ten each" 10 (Array.fold_left ( + ) 0 x))
      h;
    let total =
      Array.init 4 (fun s -> Array.fold_left (fun a x -> a + x.(s)) 0 h)
    in
    Alcotest.(check (array int)) "the deck" (counts deck) total;
    let i = Option.get (Array.find_index (( = ) deck) decks) in
    hits.(i) <- hits.(i) + 1
  done;
  Array.iteri
    (fun i p ->
      let f = float_of_int hits.(i) /. float_of_int n in
      let se = sqrt (p *. (1. -. p) /. float_of_int n) in
      Alcotest.(check bool)
        (Printf.sprintf "deck %d: %.4f vs %.4f" i f p)
        true
        (Float.abs (f -. p) <= (4. *. se) +. 1e-9))
    post

let hands =
  [| [| 3; 3; 2; 2 |]; [| 2; 3; 3; 2 |]; [| 3; 2; 2; 3 |]; [| 4; 2; 3; 1 |] |]

let none = Array.make 4 None

let obs seat before move =
  {
    L.seat;
    before;
    sizes = [| 10; 10; 10; 10 |];
    bids = none;
    offers = none;
    round = 0;
    move;
  }

let likelihoods () =
  let trade seller s =
    { suit = suits.(s); px = 5; buyer = (seller + 1) mod 4; seller; tick = 0 }
  in
  (match L.likelihood rules uniform hands ~offers:none [] [] with
  | Some (w, h) ->
      Alcotest.(check (float 0.)) "no evidence" 1. w;
      Alcotest.(check bool) "hands" true (h = hands)
  | None -> Alcotest.fail "consistent");
  (match
     L.likelihood rules uniform hands ~offers:none [ trade 3 0; trade 3 0 ] []
   with
  | Some (_, h) ->
      Alcotest.(check (array int)) "seller" [| 2; 2; 3; 1 |] h.(3);
      Alcotest.(check (array int)) "buyer" [| 5; 3; 2; 2 |] h.(0)
  | None -> Alcotest.fail "two spades to sell");
  Alcotest.(check bool)
    "sold a card it never had" true
    (L.likelihood rules uniform hands ~offers:none [ trade 3 3; trade 3 3 ] []
    = None);
  Alcotest.(check bool)
    "unbacked offer" true
    (L.likelihood rules uniform hands
       ~offers:[| None; None; None; Some { px = 9; who = 3 } |]
       [ trade 3 3 ]
       []
    = None);
  let w move policy =
    match L.likelihood rules policy hands ~offers:none [] [ obs 1 0 move ] with
    | Some (w, _) -> w
    | None -> Alcotest.fail "consistent"
  in
  let sp =
    Figgie_abs.situation rules ~seat:1 ~dealt:hands.(1) ~hand:hands.(1)
      ~trades:[] ~sizes:[| 10; 10; 10; 10 |] ~bids:none ~offers:none ~round:0
  in
  let k = Array.length sp.labels in
  Alcotest.(check (float 1e-12))
    "uniform"
    (1. /. float_of_int k)
    (w Pass uniform);
  Alcotest.(check (float 0.)) "pass under pass" 1. (w Pass (only 0));
  Alcotest.(check (float 0.)) "bid under pass" 0. (w sp.moves.(1) (only 0))

let deterministic () =
  let cfg = { L.default with samples = 4; proposals = 32 } in
  let a = L.evaluate ~domains:1 cfg rules uniform ~games:12 ~seed:3
  and b = L.evaluate ~domains:3 cfg rules uniform ~games:12 ~seed:3 in
  Alcotest.(check (array (float 0.))) "lbr" a.lbr b.lbr;
  Alcotest.(check (array (float 0.))) "base" a.base b.base;
  Alcotest.(check int) "decisions" a.stats.decisions b.stats.decisions

let passive_field () =
  let cfg = { L.default with samples = 4; proposals = 32 } in
  let r = L.evaluate cfg rules (only 0) ~games:40 ~seed:4 in
  Alcotest.(check int) "nothing to take" 0 r.stats.takes;
  Alcotest.(check (array (float 1e-9))) "no trade, same pnl" r.base r.lbr

let mean_se d =
  let n = float_of_int (Array.length d) in
  let m = Array.fold_left ( +. ) 0. d /. n in
  let v = Array.fold_left (fun a x -> a +. ((x -. m) ** 2.)) 0. d in
  (m, sqrt (v /. (n *. (n -. 1.))))

let beats_uniform () =
  let cfg =
    {
      L.default with
      samples = 8;
      proposals = 64;
      grid = [| 2; 4; 6; 8; 10; 13; 16; 20 |];
    }
  in
  let r = L.evaluate cfg rules uniform ~games:800 ~seed:5 in
  let m, se = mean_se (Array.map2 ( -. ) r.lbr r.base) in
  Alcotest.(check bool)
    (Printf.sprintf "gain %.2f, stderr %.2f" m se)
    true
    (m > 3. *. se)

let tests =
  [
    Alcotest.test_case "candidates are legal" `Quick candidates_legal;
    Alcotest.test_case "proposals" `Quick proposals_fit;
    Alcotest.test_case "likelihood" `Quick likelihoods;
    Alcotest.test_case "deterministic across domains" `Quick deterministic;
    Alcotest.test_case "passive field" `Quick passive_field;
    Alcotest.test_case "beats uniform" `Slow beats_uniform;
  ]
