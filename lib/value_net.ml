open Leduc_tree

type example = {
  position : position;
  r0 : float array;
  r1 : float array;
  v0 : float array;
  v1 : float array;
}

type t = { deck : Leduc.deck; net : Mlp.t }

let closings = [| [ Call; Call ]; [ Raise; Call ]; [ Raise; Raise; Call ] |]
let max_stake = 5.

let range rng (deck : Leduc.deck) board =
  let order =
    List.init deck.ranks Fun.id
    |> List.sort (fun a b ->
        compare (Leduc_tree.strength board a) (Leduc_tree.strength board b))
    |> Array.of_list
  in
  let r = Array.make deck.ranks 0. in
  let rec split lo hi mass =
    if hi - lo = 1 then r.(order.(lo)) <- mass
    else
      let mid = (lo + hi) / 2 and p = Rng.float rng *. mass in
      split lo mid p;
      split mid hi (mass -. p)
  in
  split 0 deck.ranks 1.;
  r

type situation = { at : position; q0 : float array; q1 : float array }

let situation (deck : Leduc.deck) rng =
  let board = Rng.int rng deck.ranks in
  let position =
    {
      first = closings.(Rng.int rng (Array.length closings));
      board = Some board;
      bets = [];
    }
  in
  let q0 = range rng deck board and q1 = range rng deck board in
  { at = position; q0; q1 }

let solve ~iterations deck s =
  let v0, v1 = Lookahead.exact ~iterations deck s.at s.q0 s.q1 in
  { position = s.at; r0 = s.q0; r1 = s.q1; v0; v1 }

let sample ~iterations deck rng = solve ~iterations deck (situation deck rng)

let label ?(domains = Domain.recommended_domain_count ()) ~iterations deck
    situations =
  let count = Array.length situations in
  let out = Array.make count None in
  let k = max 1 (min domains count) in
  Pool.run (Pool.default ()) k (fun j ->
      let i = ref j in
      while !i < count do
        out.(!i) <- Some (solve ~iterations deck situations.(!i));
        i := !i + k
      done);
  Pool.release (Pool.default ());
  Array.map Option.get out

let generate ?domains ~seed ~iterations deck count =
  label ?domains ~iterations deck
    (Array.init count (fun i ->
         situation deck (Rng.make ((seed * 1_000_003) + i))))

let total = Array.fold_left ( +. ) 0.

type encoded = {
  x : float array;
  a : float array;
  m0 : float array;
  m1 : float array;
}

let encode (deck : Leduc.deck) position r0 r1 =
  let n = deck.ranks and board = Option.get position.board in
  let s0 = total r0 and s1 = total r1 in
  let h0 = Array.map (fun x -> x /. s0) r0
  and h1 = Array.map (fun x -> x /. s1) r1 in
  let w = Leduc_tree.pairs deck (Some board) in
  let m0 =
    Array.init n (fun c0 ->
        let s = ref 0. in
        for c1 = 0 to n - 1 do
          s := !s +. (w.(c0).(c1) *. h1.(c1))
        done;
        !s)
  and m1 =
    Array.init n (fun c1 ->
        let s = ref 0. in
        for c0 = 0 to n - 1 do
          s := !s +. (w.(c0).(c1) *. h0.(c0))
        done;
        !s)
  in
  let x =
    Array.concat
      [
        h0;
        h1;
        Array.init n (fun c -> if c = board then 1. else 0.);
        [| Leduc_tree.stake position /. max_stake |];
      ]
  in
  let a =
    Array.append
      (Array.mapi (fun c m -> h0.(c) *. m) m0)
      (Array.mapi (fun c m -> h1.(c) *. m) m1)
  in
  { x; a; m0; m1 }

let dim (deck : Leduc.deck) = (3 * deck.ranks) + 1

let targets e =
  let stake = Leduc_tree.stake e.position in
  let s0 = total e.r0 and s1 = total e.r1 in
  fun (enc : encoded) ->
    let g v mass m =
      Array.mapi
        (fun c x -> if m.(c) > 0. then x /. (stake *. mass *. m.(c)) else 0.)
        v
    in
    let y = Array.append (g e.v0 s1 enc.m0) (g e.v1 s0 enc.m1) in
    let mask =
      Array.append
        (Array.map (fun m -> if m > 0. then 1. else 0.) enc.m0)
        (Array.map (fun m -> if m > 0. then 1. else 0.) enc.m1)
    in
    (y, mask)

let forward tape net rows x a =
  Autodiff.zero_sum tape
    (Mlp.forward tape net (Autodiff.const rows (Array.length x / rows) x))
    ~weights:a

let train ?(hidden = [ 64; 64 ]) ?(steps = 4000) ?(batch = 128) ?(lr = 1e-3)
    ~seed (deck : Leduc.deck) examples =
  let n = deck.ranks and d = dim deck in
  let rng = Rng.make seed in
  let net = Mlp.create rng ((d :: hidden) @ [ 2 * n ]) in
  let opt = Mlp.adam ~lr net in
  let rows =
    Array.map
      (fun e ->
        let enc = encode deck e.position e.r0 e.r1 in
        let y, mask = targets e enc in
        (enc, y, mask))
      examples
  in
  let xs = Array.make (batch * d) 0. and a = Array.make (batch * 2 * n) 0. in
  let ys = Array.make (batch * 2 * n) 0.
  and mask = Array.make (batch * 2 * n) 0. in
  let weight = Array.make batch 1. and tape = Autodiff.tape () in
  for _ = 1 to steps do
    for b = 0 to batch - 1 do
      let enc, y, m = rows.(Rng.int rng (Array.length rows)) in
      Array.blit enc.x 0 xs (b * d) d;
      Array.blit enc.a 0 a (b * 2 * n) (2 * n);
      Array.blit y 0 ys (b * 2 * n) (2 * n);
      Array.blit m 0 mask (b * 2 * n) (2 * n)
    done;
    Autodiff.reset tape;
    let out = forward tape net batch xs a in
    Autodiff.backward tape (Autodiff.huber tape out ~target:ys ~mask ~weight);
    Mlp.update opt net
  done;
  { deck; net }

let predict t position r0 r1 =
  let n = t.deck.ranks in
  let s0 = total r0 and s1 = total r1 in
  if not (s0 > 0. && s1 > 0.) then (Array.make n 0., Array.make n 0.)
  else
    let enc = encode t.deck position r0 r1 in
    let g = (forward (Autodiff.inference ()) t.net 1 enc.x enc.a).v in
    let stake = Leduc_tree.stake position in
    ( Array.init n (fun c -> stake *. s1 *. enc.m0.(c) *. g.(c)),
      Array.init n (fun c -> stake *. s0 *. enc.m1.(c) *. g.(n + c)) )

let leaf t : Lookahead.leaf = predict t

let error t examples =
  let num = ref 0. and den = ref 0. in
  Array.iter
    (fun e ->
      let enc = encode t.deck e.position e.r0 e.r1 in
      let y, mask = targets e enc in
      let g = (forward (Autodiff.inference ()) t.net 1 enc.x enc.a).v in
      Array.iteri
        (fun i w ->
          if mask.(i) > 0. then begin
            num := !num +. (w *. Float.abs (g.(i) -. y.(i)));
            den := !den +. w
          end)
        enc.a)
    examples;
  !num /. !den
