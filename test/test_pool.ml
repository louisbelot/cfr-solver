open Cfr_solver

let forever () = Pool.create ~linger:Float.infinity ()

let once_each () =
  let p = forever () in
  List.iter
    (fun d ->
      let hits = Array.init d (fun _ -> Atomic.make 0) in
      Pool.run p d (fun j -> Atomic.incr hits.(j));
      Array.iteri
        (fun j h ->
          Alcotest.(check int) (Printf.sprintf "d=%d j=%d" d j) 1 (Atomic.get h))
        hits)
    [ 3; 1; 5; 2; 6; 6; 4 ];
  Alcotest.(check int) "workers" 5 (Pool.workers p);
  Pool.shutdown p

let same_domains () =
  let p = forever () in
  let ids () =
    let seen = Array.make 4 (-1) in
    Pool.run p 4 (fun j -> seen.(j) <- (Domain.self () :> int));
    seen
  in
  let first = ids () in
  for _ = 1 to 50 do
    Alcotest.(check (array int)) "placement" first (ids ())
  done;
  Alcotest.(check int) "caller runs 0" (Domain.self () :> int) first.(0);
  Pool.shutdown p

let many_rounds () =
  let p = Pool.create () and total = Atomic.make 0 in
  for _ = 1 to 2000 do
    Pool.run p 4 (fun j -> ignore (Atomic.fetch_and_add total (j + 1)))
  done;
  Alcotest.(check int) "sum" (2000 * 10) (Atomic.get total);
  Pool.shutdown p

exception Boom of int

let failures () =
  let p = Pool.create () in
  Alcotest.check_raises "worker" (Boom 2) (fun () ->
      Pool.run p 3 (fun j -> if j = 2 then raise (Boom j)));
  Alcotest.check_raises "caller" (Boom 0) (fun () ->
      Pool.run p 3 (fun j -> if j = 0 then raise (Boom j)));
  let hits = Atomic.make 0 in
  Pool.run p 3 (fun _ -> Atomic.incr hits);
  Alcotest.(check int) "usable after" 3 (Atomic.get hits);
  Pool.shutdown p

let rejects () =
  let p = Pool.create () in
  Alcotest.check_raises "zero"
    (Invalid_argument "Pool.run: domains must be positive") (fun () ->
      Pool.run p 0 ignore);
  Pool.run p 2 ignore;
  Pool.shutdown p;
  Alcotest.(check int) "joined" 0 (Pool.workers p);
  Alcotest.check_raises "closed"
    (Invalid_argument "Pool.run: pool is shut down") (fun () ->
      Pool.run p 2 ignore)

let release_keeps_pool () =
  let p = forever () in
  let hits = Array.make 4 0 in
  Pool.run p 4 (fun j -> hits.(j) <- hits.(j) + 1);
  Alcotest.(check int) "workers" 3 (Pool.workers p);
  Pool.release p;
  Alcotest.(check int) "released" 0 (Pool.workers p);
  Pool.run p 4 (fun j -> hits.(j) <- hits.(j) + 1);
  Alcotest.(check (array int)) "twice" [| 2; 2; 2; 2 |] hits;
  Alcotest.(check int) "respawned" 3 (Pool.workers p);
  Pool.shutdown p

let rec settle p deadline =
  if Pool.workers p > 0 && Unix.gettimeofday () < deadline then begin
    Domain.cpu_relax ();
    settle p deadline
  end

let idle_workers_retire () =
  let p = Pool.create ~linger:0.001 () in
  let hits = Array.make 4 0 in
  for _ = 1 to 3 do
    Pool.run p 4 (fun j -> hits.(j) <- hits.(j) + 1);
    settle p (Unix.gettimeofday () +. 5.);
    Alcotest.(check int) "retired" 0 (Pool.workers p)
  done;
  Alcotest.(check (array int)) "every index" [| 3; 3; 3; 3 |] hits;
  Pool.shutdown p

let retiring_under_load () =
  let p = Pool.create ~linger:0. () and total = Atomic.make 0 in
  for r = 1 to 300 do
    Pool.run p
      (2 + (r mod 4))
      (fun j -> ignore (Atomic.fetch_and_add total (j + 1)))
  done;
  let expected = ref 0 in
  for r = 1 to 300 do
    let d = 2 + (r mod 4) in
    expected := !expected + (d * (d + 1) / 2)
  done;
  Alcotest.(check int) "sum" !expected (Atomic.get total);
  Pool.shutdown p

let rejects_linger () =
  Alcotest.check_raises "negative" (Invalid_argument "Pool.create: linger")
    (fun () -> ignore (Pool.create ~linger:(-1.) ()));
  Alcotest.check_raises "nan" (Invalid_argument "Pool.create: linger")
    (fun () -> ignore (Pool.create ~linger:Float.nan ()))

let map_keeps_order () =
  let xs = Array.init 37 Fun.id in
  List.iter
    (fun domains ->
      Alcotest.(check (array int))
        (Printf.sprintf "%d domains" domains)
        (Array.map (fun x -> x * x) xs)
        (Pool.map ~domains (fun x -> x * x) xs))
    [ 1; 3; 8; 64 ];
  Alcotest.(check (array int)) "empty" [||] (Pool.map ~domains:4 succ [||])

let tests =
  [
    Alcotest.test_case "runs every index once" `Quick once_each;
    Alcotest.test_case "same domain per index" `Quick same_domains;
    Alcotest.test_case "many rounds" `Quick many_rounds;
    Alcotest.test_case "failures propagate" `Quick failures;
    Alcotest.test_case "arguments and shutdown" `Quick rejects;
    Alcotest.test_case "release keeps the pool" `Quick release_keeps_pool;
    Alcotest.test_case "idle workers retire" `Quick idle_workers_retire;
    Alcotest.test_case "retiring under load" `Quick retiring_under_load;
    Alcotest.test_case "linger checked" `Quick rejects_linger;
    Alcotest.test_case "map keeps order" `Quick map_keeps_order;
  ]
