type sampling = Outcome of { epsilon : float } | External

let sampling_name = function
  | Outcome { epsilon } -> Printf.sprintf "os(%g)" epsilon
  | External -> "es"

type t = {
  board : Phantom.board;
  abstraction : Phantom.abstraction;
  sampling : sampling;
  rng : Rng.t;
  index : (int, int) Hashtbl.t;
  mutable regret : float array;
  mutable sum : float array;
  mutable used : int;
  mutable iterations : int;
  mutable touched : int;
}

let create ?(seed = 1) ?(abstraction = Phantom.Perfect) board sampling =
  (match sampling with
  | Outcome { epsilon } when not (epsilon > 0. && epsilon <= 1.) ->
      invalid_arg "Phantom_mccfr.create: epsilon must be in (0, 1]"
  | _ -> ());
  {
    board;
    abstraction;
    sampling;
    rng = Rng.make seed;
    index = Hashtbl.create 65_536;
    regret = Array.make 65_536 0.;
    sum = Array.make 65_536 0.;
    used = 0;
    iterations = 0;
    touched = 0;
  }

let slot t k n =
  let k = Phantom.abstract t.board t.abstraction k in
  match Hashtbl.find_opt t.index k with
  | Some o -> o
  | None ->
      let o = t.used in
      if o + n > Array.length t.regret then begin
        let grow a =
          let a' = Array.make (2 * Array.length a) 0. in
          Array.blit a 0 a' 0 o;
          a'
        in
        t.regret <- grow t.regret;
        t.sum <- grow t.sum
      end;
      Hashtbl.add t.index k o;
      t.used <- o + n;
      o

let current t o n =
  let s = Array.make n 0. and total = ref 0. in
  for a = 0 to n - 1 do
    let r = Float.max 0. t.regret.(o + a) in
    s.(a) <- r;
    total := !total +. r
  done;
  if !total > 0. then Array.iteri (fun a r -> s.(a) <- r /. !total) s
  else Array.fill s 0 n (1. /. float_of_int n);
  s

let terminal i u = if i = 0 then u else -.u

let rec outcome t i epsilon st opp s =
  t.touched <- t.touched + 1;
  let b = t.board in
  let acts = Array.of_list (Phantom.cells (Phantom.legal b st)) in
  let n = Array.length acts in
  let o = slot t (Phantom.key st) n in
  let sigma = current t o n in
  let next a w s' =
    match Phantom.play b st acts.(a) with
    | Phantom.Over u -> terminal i u /. s'
    | Next st' -> outcome t i epsilon st' w s'
  in
  if Phantom.mover st <> i then begin
    for a = 0 to n - 1 do
      t.sum.(o + a) <- t.sum.(o + a) +. (opp *. sigma.(a) /. s)
    done;
    let a = Rng.pick t.rng sigma 0 n in
    let p = sigma.(a) in
    next a (opp *. p) (s *. p) *. p
  end
  else begin
    let a =
      if Rng.float t.rng < epsilon then Rng.int t.rng n
      else Rng.pick t.rng sigma 0 n
    in
    let p = sigma.(a) in
    let tail =
      next a opp (s *. ((epsilon /. float_of_int n) +. ((1. -. epsilon) *. p)))
    in
    let x = opp *. tail in
    for c = 0 to n - 1 do
      t.regret.(o + c) <-
        (t.regret.(o + c) +. if c = a then x *. (1. -. p) else -.x *. p)
    done;
    tail *. p
  end

let rec external_ t i st =
  t.touched <- t.touched + 1;
  let b = t.board in
  let acts = Array.of_list (Phantom.cells (Phantom.legal b st)) in
  let n = Array.length acts in
  let o = slot t (Phantom.key st) n in
  let sigma = current t o n in
  let value a =
    match Phantom.play b st acts.(a) with
    | Phantom.Over u -> terminal i u
    | Next st' -> external_ t i st'
  in
  if Phantom.mover st <> i then begin
    for a = 0 to n - 1 do
      t.sum.(o + a) <- t.sum.(o + a) +. sigma.(a)
    done;
    value (Rng.pick t.rng sigma 0 n)
  end
  else begin
    let vals = Array.init n value in
    let v = ref 0. in
    Array.iteri (fun a x -> v := !v +. (sigma.(a) *. x)) vals;
    Array.iteri
      (fun a x -> t.regret.(o + a) <- t.regret.(o + a) +. (x -. !v))
      vals;
    !v
  end

let iterate t =
  for i = 0 to 1 do
    match t.sampling with
    | Outcome { epsilon } -> ignore (outcome t i epsilon Phantom.root 1. 1.)
    | External -> ignore (external_ t i Phantom.root)
  done;
  t.iterations <- t.iterations + 1

let run t n =
  for _ = 1 to n do
    iterate t
  done

let iterations t = t.iterations
let touched t = t.touched
let infosets t = Hashtbl.length t.index

let average t k n =
  match Hashtbl.find_opt t.index (Phantom.abstract t.board t.abstraction k) with
  | None -> Array.make n (1. /. float_of_int n)
  | Some o ->
      let total = ref 0. in
      for a = 0 to n - 1 do
        total := !total +. t.sum.(o + a)
      done;
      if !total > 0. then Array.init n (fun a -> t.sum.(o + a) /. !total)
      else Array.make n (1. /. float_of_int n)
