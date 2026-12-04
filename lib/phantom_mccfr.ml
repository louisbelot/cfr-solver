type sampling = Outcome of { epsilon : float } | External

let sampling_name = function
  | Outcome { epsilon } -> Printf.sprintf "os(%g)" epsilon
  | External -> "es"

type discount = { every : int; alpha : float; beta : float; gamma : float }

let linear every = { every; alpha = 1.; beta = 1.; gamma = 1. }
let dcfr every = { every; alpha = 1.5; beta = 0.; gamma = 2. }

type baseline = Infoset of float | History of { rate : float; bits : int }

let baseline_name = function
  | Infoset r -> Printf.sprintf "infoset(%g)" r
  | History { rate; bits } -> Printf.sprintf "history(%g,2^%d)" rate bits

type t = {
  board : Phantom.board;
  abstraction : Phantom.abstraction;
  sampling : sampling;
  baseline : baseline option;
  floor : float;
  weighted : bool;
  discount : discount option;
  train : Rng.t;
  probe : Rng.t;
  mutable rng : Rng.t;
  index : (int, int) Hashtbl.t;
  mutable regret : float array;
  mutable sum : float array;
  mutable base : float array;
  tags : int array;
  hist : float array;
  mutable used : int;
  mutable iterations : int;
  mutable touched : int;
  mutable learning : bool;
  mutable correcting : bool;
}

let create ?(seed = 1) ?(abstraction = Phantom.Perfect) ?baseline
    ?(floor = neg_infinity) ?(linear_average = false) ?discount board sampling =
  (match sampling with
  | Outcome { epsilon } when not (epsilon > 0. && epsilon <= 1.) ->
      invalid_arg "Phantom_mccfr.create: epsilon must be in (0, 1]"
  | External when baseline <> None ->
      invalid_arg "Phantom_mccfr.create: baselines need outcome sampling"
  | _ -> ());
  (match baseline with
  | Some (Infoset r | History { rate = r; _ }) when not (r > 0. && r <= 1.) ->
      invalid_arg "Phantom_mccfr.create: baseline rate must be in (0, 1]"
  | Some (History { bits; _ }) when bits < 1 || bits > 30 ->
      invalid_arg "Phantom_mccfr.create: baseline table bits must be in [1, 30]"
  | _ -> ());
  (match discount with
  | Some d when d.every < 1 ->
      invalid_arg "Phantom_mccfr.create: discount period must be positive"
  | _ -> ());
  let size = 65_536 in
  let train = Rng.make seed in
  {
    board;
    abstraction;
    sampling;
    baseline;
    floor;
    weighted = linear_average;
    discount;
    train;
    probe = Rng.split (Rng.copy train);
    rng = train;
    index = Hashtbl.create size;
    regret = Array.make size 0.;
    sum = Array.make size 0.;
    base =
      (match baseline with Some (Infoset _) -> Array.make size 0. | _ -> [||]);
    tags =
      (match baseline with
      | Some (History { bits; _ }) -> Array.make (1 lsl bits) (-1)
      | _ -> [||]);
    hist =
      (match baseline with
      | Some (History { bits; _ }) -> Array.make ((1 lsl bits) * board.cells) 0.
      | _ -> [||]);
    used = 0;
    iterations = 0;
    touched = 0;
    learning = true;
    correcting = true;
  }

let grow a o =
  let a' = Array.make (2 * Array.length a) 0. in
  Array.blit a 0 a' 0 o;
  a'

let slot t k n =
  let k = Phantom.abstract t.board t.abstraction k in
  match Hashtbl.find_opt t.index k with
  | Some o -> o
  | None ->
      let o = t.used in
      if o + n > Array.length t.regret then begin
        t.regret <- grow t.regret o;
        t.sum <- grow t.sum o;
        if Array.length t.base > 0 then t.base <- grow t.base o
      end;
      Hashtbl.add t.index k o;
      t.used <- o + n;
      o

let matching regret o n =
  let s = Array.make n 0. and total = ref 0. in
  for a = 0 to n - 1 do
    let r = Float.max 0. regret.(o + a) in
    s.(a) <- r;
    total := !total +. r
  done;
  if !total > 0. then Array.iteri (fun a r -> s.(a) <- r /. !total) s
  else Array.fill s 0 n (1. /. float_of_int n);
  s

let mix (k, k') =
  let x = k * 0x3C79AC492BA7B653 lxor (k' * 0x1C69B3F74AC4AE35) in
  let x = x lxor (x lsr 29) * 0x2545F4914F6CDD1D in
  x lxor (x lsr 32) land max_int

let signed i u = if i = 0 then u else -.u
let weight t = if t.weighted then float_of_int (t.iterations + 1) else 1.

let accumulate t o n sigma w =
  if t.learning then
    for a = 0 to n - 1 do
      t.sum.(o + a) <- t.sum.(o + a) +. (w *. sigma.(a))
    done

let regret t o c x =
  t.regret.(o + c) <- Float.max t.floor (t.regret.(o + c) +. x)

let rec outcome t i epsilon st w =
  t.touched <- t.touched + 1;
  let b = t.board in
  let acts = Array.of_list (Phantom.cells (Phantom.legal b st)) in
  let n = Array.length acts in
  let o = slot t (Phantom.key st) n in
  let sigma = matching t.regret o n in
  let rate, store, off, fresh =
    match t.baseline with
    | None -> (0., [||], 0, false)
    | Some (Infoset r) -> (r, t.base, o, false)
    | Some (History { rate; _ }) ->
        let h = mix (Phantom.history st) in
        let j = h land (Array.length t.tags - 1) in
        let fresh = t.tags.(j) <> h in
        if fresh && t.learning then begin
          t.tags.(j) <- h;
          Array.fill t.hist (j * b.cells) b.cells 0.
        end;
        (rate, t.hist, j * b.cells, fresh)
  in
  let known = rate > 0. && t.correcting && not fresh in
  let base c = if known then signed i store.(off + c) else 0. in
  let child a w =
    match Phantom.play b st acts.(a) with
    | Phantom.Over u -> signed i u
    | Next st' -> outcome t i epsilon st' w
  in
  let learn a ua =
    if rate > 0. && t.learning then begin
      let x = store.(off + a) in
      store.(off + a) <- x +. (rate *. (signed i ua -. x))
    end
  in
  let expected = ref 0. in
  for c = 0 to n - 1 do
    expected := !expected +. (sigma.(c) *. base c)
  done;
  if Phantom.mover st <> i then begin
    accumulate t o n sigma (w *. weight t);
    let a = Rng.pick t.rng sigma 0 n in
    let ua = child a w in
    learn a ua;
    !expected +. ua -. base a
  end
  else begin
    let a =
      if Rng.float t.rng < epsilon then Rng.int t.rng n
      else Rng.pick t.rng sigma 0 n
    in
    let xi = (epsilon /. float_of_int n) +. ((1. -. epsilon) *. sigma.(a)) in
    let ua = child a (w /. xi) in
    learn a ua;
    let corrected = base a +. ((ua -. base a) /. xi) in
    let v = !expected +. (sigma.(a) *. (corrected -. base a)) in
    if t.learning then
      for c = 0 to n - 1 do
        regret t o c (w *. ((if c = a then corrected else base c) -. v))
      done;
    v
  end

let rec external_ t i st =
  t.touched <- t.touched + 1;
  let b = t.board in
  let acts = Array.of_list (Phantom.cells (Phantom.legal b st)) in
  let n = Array.length acts in
  let o = slot t (Phantom.key st) n in
  let sigma = matching t.regret o n in
  let value a =
    match Phantom.play b st acts.(a) with
    | Phantom.Over u -> signed i u
    | Next st' -> external_ t i st'
  in
  if Phantom.mover st <> i then begin
    accumulate t o n sigma (weight t);
    value (Rng.pick t.rng sigma 0 n)
  end
  else begin
    let vals = Array.init n value in
    let v = ref 0. in
    Array.iteri (fun a x -> v := !v +. (sigma.(a) *. x)) vals;
    Array.iteri (fun a x -> regret t o a (x -. !v)) vals;
    !v
  end

let traverse t i =
  match t.sampling with
  | Outcome { epsilon } -> outcome t i epsilon Phantom.root 1.
  | External -> external_ t i Phantom.root

let discount t d =
  let k = float_of_int (t.iterations / d.every) in
  let scale p = if p = neg_infinity then 0. else (k ** p) /. ((k ** p) +. 1.) in
  let up = scale d.alpha and down = scale d.beta in
  let avg = (k /. (k +. 1.)) ** d.gamma in
  for j = 0 to t.used - 1 do
    let r = t.regret.(j) in
    t.regret.(j) <- (r *. if r > 0. then up else down);
    t.sum.(j) <- t.sum.(j) *. avg
  done

let iterate t =
  for i = 0 to 1 do
    ignore (traverse t i)
  done;
  t.iterations <- t.iterations + 1;
  match t.discount with
  | Some d when t.iterations mod d.every = 0 -> discount t d
  | _ -> ()

let run t n =
  for _ = 1 to n do
    iterate t
  done

let estimate ?(baseline = true) t i =
  (match t.sampling with
  | Outcome _ -> ()
  | External -> invalid_arg "Phantom_mccfr.estimate: needs outcome sampling");
  t.learning <- false;
  t.correcting <- baseline;
  t.rng <- t.probe;
  let touched = t.touched in
  let v = traverse t i in
  t.learning <- true;
  t.correcting <- true;
  t.rng <- t.train;
  t.touched <- touched;
  v

let iterations t = t.iterations
let touched t = t.touched
let infosets t = Hashtbl.length t.index

let lookup t k n f =
  match Hashtbl.find_opt t.index (Phantom.abstract t.board t.abstraction k) with
  | None -> Array.make n (1. /. float_of_int n)
  | Some o -> f o

let average t k n =
  lookup t k n (fun o ->
      let total = ref 0. in
      for a = 0 to n - 1 do
        total := !total +. t.sum.(o + a)
      done;
      if !total > 0. then Array.init n (fun a -> t.sum.(o + a) /. !total)
      else Array.make n (1. /. float_of_int n))

let current t k n = lookup t k n (fun o -> matching t.regret o n)
