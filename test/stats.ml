type t = {
  mutable n : int;
  mutable peak : float;
  sum : float array;
  sq : float array;
}

let create k = { n = 0; peak = 0.; sum = Array.make k 0.; sq = Array.make k 0. }

let add t xs =
  t.n <- t.n + 1;
  Array.iteri
    (fun k x ->
      t.peak <- Float.max t.peak (Float.abs x);
      t.sum.(k) <- t.sum.(k) +. x;
      t.sq.(k) <- t.sq.(k) +. (x *. x))
    xs

let mean t k = t.sum.(k) /. float_of_int t.n

let stderr t k ~expected =
  let n = float_of_int t.n and m = mean t k in
  let var = Float.max 0. ((t.sq.(k) /. n) -. (m *. m)) in
  Float.sqrt (Float.max var (t.peak *. Float.abs expected) /. n)
