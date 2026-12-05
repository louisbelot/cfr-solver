open Cfr_solver

let random rng n = Array.init n (fun _ -> (2. *. Rng.float rng) -. 1.)

let graph rng =
  let x = Autodiff.const 3 4 (random rng 12)
  and w1 = Autodiff.param 4 5 (random rng 20)
  and b1 = Autodiff.param 1 5 (random rng 5)
  and w2 = Autodiff.param 5 3 (random rng 15)
  and b2 = Autodiff.param 1 3 (random rng 3) in
  let forward tape =
    let h =
      Autodiff.relu tape (Autodiff.add_bias tape (Autodiff.matmul tape x w1) b1)
    in
    Autodiff.add_bias tape (Autodiff.matmul tape h w2) b2
  in
  (forward, [ w1; b1; w2; b2 ])

let mask = [| 1.; 1.; 0.; 1.; 1.; 1.; 1.; 0.; 1. |]
let weight = [| 1.; 0.5; 2. |]

let mse rng =
  let target = random rng 9 in
  fun tape out -> Autodiff.mse tape out ~target ~mask ~weight

let xent _ =
  let target = [| 0.25; 0.75; 0.; 0.2; 0.3; 0.5; 1.; 0.; 0. |] in
  fun tape out -> Autodiff.cross_entropy tape out ~target ~mask ~weight

let huber rng =
  let target = Array.map (fun x -> 3. *. x) (random rng 9) in
  fun tape out -> Autodiff.huber tape out ~target ~mask ~weight

let shares = [| 0.5; 0.; 2.; 1.; 1.; 1.; 0.; 0.; 0. |]

let zero_sum rng =
  let target = random rng 9 in
  fun tape out ->
    Autodiff.mse tape
      (Autodiff.zero_sum tape out ~weights:shares)
      ~target ~mask ~weight

let gradcheck make () =
  let rng = Rng.make 3 in
  let forward, params = graph rng in
  let loss = make rng in
  let value () =
    let tape = Autodiff.inference () in
    (loss tape (forward tape) : Autodiff.t).v.(0)
  in
  let tape = Autodiff.tape () in
  Autodiff.backward tape (loss tape (forward tape));
  List.iter
    (fun (p : Autodiff.t) ->
      Array.iteri
        (fun i g ->
          let x = p.v.(i) and h = 1e-6 in
          p.v.(i) <- x +. h;
          let up = value () in
          p.v.(i) <- x -. h;
          let down = value () in
          p.v.(i) <- x;
          let numeric = (up -. down) /. (2. *. h) in
          if Float.abs (numeric -. g) > 1e-6 *. Float.max 1. (Float.abs g) then
            Alcotest.failf "gradient %g, finite difference %g" g numeric)
        p.g)
    params

let masked_entries_ignored () =
  let x = Autodiff.param 1 3 [| 0.3; 5.; -1. |] in
  let tape = Autodiff.tape () in
  let l =
    Autodiff.mse tape x ~target:[| 0.; 0.; 0. |] ~mask:[| 1.; 0.; 1. |]
      ~weight:[| 1. |]
  in
  Alcotest.(check (float 1e-12)) "loss" (0.09 +. 1.) l.v.(0);
  Autodiff.backward tape l;
  Alcotest.(check (array (float 1e-12))) "grad" [| 0.6; 0.; -2. |] x.g

let softmax () =
  let x = Autodiff.const 2 3 [| 1.; 2.; 300.; 0.; 0.; 0. |] in
  let p = Autodiff.softmax ~mask:[| 1.; 1.; 0.; 1.; 1.; 1. |] x in
  let e = exp 1. in
  Alcotest.(check (array (float 1e-12)))
    "masked rows"
    [| 1. /. (1. +. e); e /. (1. +. e); 0.; 1. /. 3.; 1. /. 3.; 1. /. 3. |]
    p

let inference_records_nothing () =
  let w = Autodiff.param 2 2 [| 1.; 2.; 3.; 4. |] in
  let tape = Autodiff.inference () in
  let y = Autodiff.matmul tape (Autodiff.const 1 2 [| 1.; 1. |]) w in
  Alcotest.(check (array (float 0.))) "value" [| 4.; 6. |] y.v;
  Alcotest.(check int) "no grad buffer" 0 (Array.length y.g)

let naive_matmul () =
  let gen =
    QCheck2.Gen.(
      let* n = int_range 1 11 and* k = int_range 1 11 and* m = int_range 1 11 in
      let entry = oneof [ return 0.; float_range (-1.) 1. ] in
      let* a = array_size (return (n * k)) entry
      and* b = array_size (return (k * m)) entry
      and* g = array_size (return (n * m)) (float_range (-1.) 1.) in
      return (n, k, m, a, b, g))
  in
  let prop (n, k, m, av, bv, gv) =
    let a = Autodiff.param n k (Array.copy av)
    and b = Autodiff.param k m (Array.copy bv) in
    let tape = Autodiff.tape () in
    let c = Autodiff.matmul tape a b in
    let half = float_of_int n /. 2. in
    let target = Array.mapi (fun i g -> c.v.(i) -. (g *. half)) gv in
    Autodiff.backward tape
      (Autodiff.mse tape c ~target
         ~mask:(Array.make (n * m) 1.)
         ~weight:(Array.make n 1.));
    let near x y = Float.abs (x -. y) <= 1e-12 in
    let ok = ref true in
    for i = 0 to n - 1 do
      for j = 0 to m - 1 do
        let s = ref 0. in
        for p = 0 to k - 1 do
          s := !s +. (av.((i * k) + p) *. bv.((p * m) + j))
        done;
        ok := !ok && near c.v.((i * m) + j) !s
      done;
      for p = 0 to k - 1 do
        let s = ref 0. in
        for j = 0 to m - 1 do
          s := !s +. (gv.((i * m) + j) *. bv.((p * m) + j))
        done;
        ok := !ok && near a.g.((i * k) + p) !s
      done
    done;
    for p = 0 to k - 1 do
      for j = 0 to m - 1 do
        let s = ref 0. in
        for i = 0 to n - 1 do
          s := !s +. (av.((i * k) + p) *. gv.((i * m) + j))
        done;
        ok := !ok && near b.g.((p * m) + j) !s
      done
    done;
    !ok
  in
  QCheck2.Test.check_exn
    (QCheck2.Test.make ~count:300 ~name:"blocked matmul" gen prop)

let zero_sum_holds () =
  let rng = Rng.make 5 in
  let x = Autodiff.const 3 3 (random rng 9) in
  let y = Autodiff.zero_sum (Autodiff.inference ()) x ~weights:shares in
  for i = 0 to 1 do
    let dot = ref 0. in
    for j = 0 to 2 do
      dot := !dot +. (shares.((3 * i) + j) *. y.v.((3 * i) + j))
    done;
    Alcotest.(check (float 1e-12)) "weighted sum" 0. !dot
  done;
  Alcotest.(check (array (float 0.)))
    "zero weights untouched" (Array.sub x.v 6 3) (Array.sub y.v 6 3)

let huber_regions () =
  let tape = Autodiff.inference () in
  let x = Autodiff.const 1 2 [| 0.5; 4. |] in
  let l =
    Autodiff.huber tape x ~target:[| 0.; 0. |] ~mask:[| 1.; 1. |]
      ~weight:[| 1. |]
  in
  Alcotest.(check (float 1e-12)) "quadratic plus linear" (0.125 +. 3.5) l.v.(0)

let tests =
  [
    Alcotest.test_case "matmul against triple loop" `Quick naive_matmul;
    Alcotest.test_case "mse gradient" `Quick (gradcheck mse);
    Alcotest.test_case "cross-entropy gradient" `Quick (gradcheck xent);
    Alcotest.test_case "huber gradient" `Quick (gradcheck huber);
    Alcotest.test_case "zero-sum gradient" `Quick (gradcheck zero_sum);
    Alcotest.test_case "zero-sum layer" `Quick zero_sum_holds;
    Alcotest.test_case "huber regions" `Quick huber_regions;
    Alcotest.test_case "masked entries ignored" `Quick masked_entries_ignored;
    Alcotest.test_case "masked softmax" `Quick softmax;
    Alcotest.test_case "inference tape" `Quick inference_records_nothing;
  ]
