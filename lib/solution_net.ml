open Leduc_tree

type example = {
  position : position;
  q0 : float array;
  q1 : float array;
  u : float array;
}

type t = { deck : Leduc.deck; net : Mlp.t }

let unit n c = Array.init n (fun i -> if i = c then 1. else 0.)

let weights (deck : Leduc.deck) position =
  let n = deck.ranks in
  let w = Leduc_tree.pairs deck position.board in
  Array.init (n * n) (fun i -> w.(i / n).(i mod n))

let matrix (deck : Leduc.deck) position (e : Lookahead.evaluator) =
  let n = deck.ranks and stake = Leduc_tree.stake position in
  let w = weights deck position in
  let cols = Array.init n (fun c1 -> fst (e (Array.make n 1.) (unit n c1))) in
  Array.init (n * n) (fun i ->
      if w.(i) > 0. then cols.(i mod n).(i / n) /. (stake *. w.(i)) else 0.)

let evaluator (deck : Leduc.deck) position u : Lookahead.evaluator =
  let n = deck.ranks and stake = Leduc_tree.stake position in
  let m = Array.map2 (fun w x -> stake *. w *. x) (weights deck position) u in
  fun r0 r1 ->
    let v0 = Array.make n 0. and v1 = Array.make n 0. in
    for c0 = 0 to n - 1 do
      for c1 = 0 to n - 1 do
        let x = m.((c0 * n) + c1) in
        v0.(c0) <- v0.(c0) +. (x *. r1.(c1));
        v1.(c1) <- v1.(c1) -. (x *. r0.(c0))
      done
    done;
    (v0, v1)

let solve ~iterations deck (s : Value_net.situation) =
  let e = Lookahead.solver ~iterations deck s.at s.q0 s.q1 in
  { position = s.at; q0 = s.q0; q1 = s.q1; u = matrix deck s.at e }

let label ?domains ~iterations deck situations =
  Pool.map ?domains (solve ~iterations deck) situations

let generate ?domains ~seed ~iterations deck count =
  label ?domains ~iterations deck
    (Array.init count (fun i ->
         Value_net.situation deck (Rng.make ((seed * 1_000_003) + i))))

let mask deck position =
  Array.map (fun w -> if w > 0. then 1. else 0.) (weights deck position)

let reach (deck : Leduc.deck) e =
  let n = deck.ranks in
  let p =
    Array.mapi
      (fun i w -> w *. e.q0.(i / n) *. e.q1.(i mod n))
      (weights deck e.position)
  in
  let total = Array.fold_left ( +. ) 0. p in
  if total > 0. then Array.map (fun x -> float_of_int (n * n) *. x /. total) p
  else p

let train ?(hidden = [ 64; 64 ]) ?(steps = 4000) ?(batch = 128) ?(lr = 1e-3)
    ~seed (deck : Leduc.deck) examples =
  let k = deck.ranks * deck.ranks and d = Value_net.dim deck in
  let rng = Rng.make seed in
  let net = Mlp.create rng ((d :: hidden) @ [ k ]) in
  let opt = Mlp.adam ~lr net in
  let rows =
    Array.map
      (fun e ->
        (Value_net.features deck e.position e.q0 e.q1, e.u, reach deck e))
      examples
  in
  let xs = Array.make (batch * d) 0. and ys = Array.make (batch * k) 0. in
  let ms = Array.make (batch * k) 0. and weight = Array.make batch 1. in
  let tape = Autodiff.tape () in
  for _ = 1 to steps do
    for b = 0 to batch - 1 do
      let x, y, m = rows.(Rng.int rng (Array.length rows)) in
      Array.blit x 0 xs (b * d) d;
      Array.blit y 0 ys (b * k) k;
      Array.blit m 0 ms (b * k) k
    done;
    Autodiff.reset tape;
    let out = Mlp.forward tape net (Autodiff.const batch d xs) in
    Autodiff.backward tape (Autodiff.huber tape out ~target:ys ~mask:ms ~weight);
    Mlp.update opt net
  done;
  { deck; net }

let payoffs t position q0 q1 =
  let mass r = Array.fold_left ( +. ) 0. r > 0. in
  let k = t.deck.ranks * t.deck.ranks in
  if not (mass q0 && mass q1) then Array.make k 0.
  else
    let u =
      Mlp.predict t.net ~rows:1 (Value_net.features t.deck position q0 q1)
    in
    Array.map2 ( *. ) u (mask t.deck position)

let solver t : Lookahead.solver =
 fun position q0 q1 -> evaluator t.deck position (payoffs t position q0 q1)

let leaf t : Lookahead.leaf =
 fun position r0 r1 -> solver t position r0 r1 r0 r1

let error t examples =
  let num = ref 0. and den = ref 0. in
  Array.iter
    (fun e ->
      let n = t.deck.ranks and w = weights t.deck e.position in
      let g = payoffs t e.position e.q0 e.q1 in
      Array.iteri
        (fun i x ->
          let p = w.(i) *. e.q0.(i / n) *. e.q1.(i mod n) in
          num := !num +. (p *. Float.abs (g.(i) -. x));
          den := !den +. p)
        e.u)
    examples;
  !num /. !den
