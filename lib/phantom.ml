type board = {
  name : string;
  cells : int;
  lines : int array;
  won : bool array;
  size : int array;
  abrupt : bool;
}

let popcount m =
  let rec go m n = if m = 0 then n else go (m land (m - 1)) (n + 1) in
  go m 0

let make name cells lines =
  if cells < 1 || cells > 9 then invalid_arg "Phantom.make: 1 to 9 cells";
  let won =
    Array.init (1 lsl cells) (fun m ->
        Array.exists (fun l -> m land l = l) lines)
  in
  {
    name;
    cells;
    lines;
    won;
    size = Array.init (1 lsl cells) popcount;
    abrupt = false;
  }

let grid ~rows ~cols ~k =
  if rows < 1 || cols < 1 || k < 1 then invalid_arg "Phantom.grid";
  let run r c (dr, dc) =
    let er = r + ((k - 1) * dr) and ec = c + ((k - 1) * dc) in
    if er < 0 || er >= rows || ec < 0 || ec >= cols then None
    else
      Some
        (List.fold_left
           (fun m i -> m lor (1 lsl (((r + (i * dr)) * cols) + c + (i * dc))))
           0 (List.init k Fun.id))
  in
  let lines =
    List.concat_map
      (fun cell ->
        List.filter_map
          (run (cell / cols) (cell mod cols))
          (if k = 1 then [ (0, 1) ] else [ (0, 1); (1, 0); (1, 1); (1, -1) ]))
      (List.init (rows * cols) Fun.id)
  in
  make
    (Printf.sprintf "%dx%d-%d" rows cols k)
    (rows * cols)
    (Array.of_list (List.sort_uniq compare lines))

let standard = grid ~rows:3 ~cols:3 ~k:3
let abrupt b = { b with abrupt = true; name = b.name ^ "-abrupt" }

type state = {
  mine : int;
  theirs : int;
  known : int;
  known' : int;
  seq : int;
  seq' : int;
  mover : int;
}

let root =
  { mine = 0; theirs = 0; known = 0; known' = 0; seq = 0; seq' = 0; mover = 0 }

let base b = (2 * b.cells) + 1
let full b = (1 lsl b.cells) - 1
let mover st = st.mover
let legal b st = full b land lnot (st.mine lor st.known)
let key st = (2 * st.seq) + st.mover
let history st = (key st, (2 * st.seq') + 1 - st.mover)

let cells mask =
  let rec go m acc =
    if m = 0 then List.rev acc
    else
      let low = m land -m in
      go (m lxor low) (popcount (low - 1) :: acc)
  in
  go mask []

type step = Next of state | Over of float

let play b st c =
  let bit = 1 lsl c in
  if st.theirs land bit <> 0 then
    let known = st.known lor bit and seq = (st.seq * base b) + (2 * c) + 2 in
    if b.abrupt then
      Next
        {
          mine = st.theirs;
          theirs = st.mine;
          known = st.known';
          known' = known;
          seq = st.seq';
          seq' = seq;
          mover = 1 - st.mover;
        }
    else Next { st with known; seq }
  else
    let mine = st.mine lor bit in
    if b.won.(mine) then Over (if st.mover = 0 then 1. else -1.)
    else if b.size.(mine lor st.theirs) = b.cells then Over 0.
    else
      Next
        {
          mine = st.theirs;
          theirs = mine;
          known = st.known';
          known' = st.known;
          seq = st.seq';
          seq' = (st.seq * base b) + (2 * c) + 1;
          mover = 1 - st.mover;
        }

let describe b k =
  let rec digits s acc =
    if s = 0 then acc else digits (s / base b) ((s mod base b) :: acc)
  in
  let attempt d =
    let c = (d - 1) / 2 in
    if d land 1 = 0 then Printf.sprintf "%dx" c else string_of_int c
  in
  String.concat " "
    (Printf.sprintf "P%d" (k land 1) :: List.map attempt (digits (k lsr 1) []))

type history = Live of state | Done of float

module Make (B : sig
  val board : board
end) =
struct
  type nonrec history = history

  let name = "phantom-" ^ B.board.name
  let root = Live root

  let node = function
    | Done u -> Game.Terminal u
    | Live st ->
        Game.Decision
          {
            player = (if st.mover = 0 then Game.P0 else P1);
            infoset = describe B.board (key st);
            actions =
              List.map
                (fun c ->
                  ( string_of_int c,
                    match play B.board st c with
                    | Next s -> Live s
                    | Over u -> Done u ))
                (cells (legal B.board st));
          }
end

let game board =
  (module Make (struct
    let board = board
  end) : Game.S)

type sizes = {
  histories : int;
  terminals : int;
  infosets : int array;
  pairs : int array;
}

let histories b =
  let memo = Hashtbl.create 65_536 and w = b.cells in
  let rec go st =
    let k =
      st.mine lor (st.theirs lsl w)
      lor (st.known lsl (2 * w))
      lor (st.known' lsl (3 * w))
    in
    match Hashtbl.find_opt memo k with
    | Some r -> r
    | None ->
        let r =
          List.fold_left
            (fun (h, z) c ->
              match play b st c with
              | Over _ -> (h + 1, z + 1)
              | Next s ->
                  let h', z' = go s in
                  (h + h', z + z'))
            (1, 0)
            (cells (legal b st))
        in
        Hashtbl.add memo k r;
        r
  in
  go root

type index = {
  count : int;
  pairs : int;
  off : int array;
  open_ : int array;
  keys : int array;
  fail : int array;
  succ : int array;
}

let index b p =
  let ids = ref 0 and used = ref 0 in
  let vec () = ref (Array.make 1024 (-1)) in
  let off = vec () and open_ = vec () and keys = vec () in
  let fail = vec () and succ = vec () in
  let ensure a n =
    if n > Array.length !a then begin
      let a' = Array.make (max n (2 * Array.length !a)) (-1) in
      Array.blit !a 0 a' 0 (Array.length !a);
      a := a'
    end
  in
  let stamp = Array.make (1 lsl (2 * b.cells)) 0 and clock = ref 0 in
  let respond m ws =
    incr clock;
    let add acc w =
      if stamp.(w) = !clock then acc
      else begin
        stamp.(w) <- !clock;
        w :: acc
      end
    in
    List.fold_left
      (fun acc w ->
        let f = w land full b and kq = w lsr b.cells in
        let acc =
          List.fold_left
            (fun acc c ->
              let g = f lor (1 lsl c) in
              if b.won.(g) || b.size.(g lor m) = b.cells then acc
              else add acc (g lor (kq lsl b.cells)))
            acc
            (cells (full b land lnot (f lor m)))
        in
        if b.abrupt then
          List.fold_left
            (fun acc c -> add acc (f lor ((kq lor (1 lsl c)) lsl b.cells)))
            acc
            (cells (m land lnot kq))
        else acc)
      [] ws
  in
  let rec decide m k fs seq =
    let id = !ids and o = !used and avail = full b land lnot (m lor k) in
    incr ids;
    used := o + popcount avail;
    List.iter (fun a -> ensure a !ids) [ off; open_; keys ];
    ensure fail !used;
    ensure succ !used;
    !off.(id) <- o;
    !open_.(id) <- avail;
    !keys.(id) <- (2 * seq) + p;
    List.iteri
      (fun j c ->
        let bit = 1 lsl c in
        let hit, miss = List.partition (fun w -> w land bit <> 0) fs in
        let hit = if b.abrupt then respond m hit else hit in
        if hit <> [] then begin
          let child = decide m (k lor bit) hit ((seq * base b) + (2 * c) + 2) in
          !fail.(o + j) <- child
        end;
        let m' = m lor bit in
        let live =
          List.filter (fun w -> b.size.(w land full b lor m') < b.cells) miss
        in
        if (not b.won.(m')) && live <> [] then
          begin match respond m' live with
          | [] -> ()
          | next ->
              let child = decide m' k next ((seq * base b) + (2 * c) + 1) in
              !succ.(o + j) <- child
          end)
      (cells avail);
    id
  in
  (match p with
  | 0 -> ignore (decide 0 0 [ 0 ] 0)
  | _ -> (
      match respond 0 [ 0 ] with [] -> () | fs -> ignore (decide 0 0 fs 0)));
  let trim a n = Array.sub !a 0 n in
  {
    count = !ids;
    pairs = !used;
    off = trim off !ids;
    open_ = trim open_ !ids;
    keys = trim keys !ids;
    fail = trim fail !used;
    succ = trim succ !used;
  }

let infosets b p =
  let ix = index b p in
  (ix.count, ix.pairs)

let sizes b =
  let histories, terminals = histories b in
  let i0, s0 = infosets b 0 and i1, s1 = infosets b 1 in
  { histories; terminals; infosets = [| i0; i1 |]; pairs = [| s0; s1 |] }

type abstraction = Perfect | Fosf | Foi | Fos | Foe

let abstraction_name = function
  | Perfect -> "perfect"
  | Fosf -> "fosf"
  | Foi -> "foi"
  | Fos -> "fos"
  | Foe -> "foe"

let abstract b a k =
  if a = Perfect then k
  else
    let rec digits s acc =
      if s = 0 then acc else digits (s / base b) ((s mod base b) :: acc)
    in
    let failed d = d land 1 = 0 and cell d = (d - 1) / 2 in
    let decimal = List.fold_left (fun n d -> (n * 10) + cell d + 1) 0 in
    let mask = List.fold_left (fun m d -> m lor (1 lsl cell d)) 0 in
    let code =
      match a with
      | Perfect | Fosf ->
          let rec turns acc pending = function
            | [] -> List.rev_append acc (List.sort compare pending)
            | d :: rest when failed d -> turns acc (d :: pending) rest
            | d :: rest ->
                turns
                  (d :: List.rev_append (List.sort compare pending) acc)
                  [] rest
          in
          List.fold_left
            (fun n d -> (n * base b) + d)
            0
            (turns [] [] (digits (k lsr 1) []))
      | Foi | Fos | Foe -> (
          let fails, hits = List.partition failed (digits (k lsr 1) []) in
          match a with
          | Foi -> (decimal fails * 1_000_000_000) + decimal hits
          | Fos -> (decimal fails lsl b.cells) lor mask hits
          | _ -> (mask fails lsl b.cells) lor mask hits)
    in
    (2 * code) + (k land 1)

let abstract_sizes b a =
  let seen = Hashtbl.create 65_536 and pairs = ref 0 in
  for p = 0 to 1 do
    let ix = index b p in
    for id = 0 to ix.count - 1 do
      let k = abstract b a ix.keys.(id) in
      if not (Hashtbl.mem seen k) then begin
        Hashtbl.add seen k ();
        pairs := !pairs + popcount ix.open_.(id)
      end
    done
  done;
  (Hashtbl.length seen, !pairs)

type policy = int -> int -> float array

let of_strategy b s k n = Strategy.probs s (describe b k) ~n

let playout b rng (pis : policy array) =
  let rec go st =
    let acts = Array.of_list (cells (legal b st)) in
    let n = Array.length acts in
    let a = Rng.pick rng (pis.(st.mover) (key st) n) 0 n in
    match play b st acts.(a) with Over u -> u | Next st' -> go st'
  in
  go root

type frontier = {
  mutable ids : int array;
  mutable fs : int array;
  mutable ws : float array;
  mutable len : int;
}

let frontier () =
  {
    ids = Array.make 64 0;
    fs = Array.make 64 0;
    ws = Array.make 64 0.;
    len = 0;
  }

let push q id f w =
  if q.len = Array.length q.ids then begin
    let n = 2 * q.len in
    let grow a z =
      let a' = Array.make n z in
      Array.blit a 0 a' 0 q.len;
      a'
    in
    q.ids <- grow q.ids 0;
    q.fs <- grow q.fs 0;
    q.ws <- grow q.ws 0.
  end;
  q.ids.(q.len) <- id;
  q.fs.(q.len) <- f;
  q.ws.(q.len) <- w;
  q.len <- q.len + 1

let best_response ?(domains = 1) b (pi : policy) p =
  if domains < 1 then invalid_arg "Phantom.best_response: domains";
  let ix = index b (1 - p) in
  let probs = Array.make ix.pairs 0. in
  for id = 0 to ix.count - 1 do
    let n = popcount ix.open_.(id) in
    Array.blit (pi ix.keys.(id) n) 0 probs ix.off.(id) n
  done;
  let respond m src dst =
    dst.len <- 0;
    let term = ref 0. in
    let rec turn id f w =
      let o = ix.off.(id) in
      let rest = ref ix.open_.(id) and j = ref 0 in
      while !rest <> 0 do
        let bit = !rest land - !rest in
        rest := !rest lxor bit;
        let pr = probs.(o + !j) in
        if pr > 0. then begin
          let w = w *. pr in
          if m land bit <> 0 then
            if b.abrupt then push dst ix.fail.(o + !j) f w
            else turn ix.fail.(o + !j) f w
          else
            let g = f lor bit in
            if b.won.(g) then term := !term -. w
            else if b.size.(g lor m) < b.cells then
              push dst ix.succ.(o + !j) g w
        end;
        incr j
      done
    in
    for s = 0 to src.len - 1 do
      turn src.ids.(s) src.fs.(s) src.ws.(s)
    done;
    !term
  in
  let solve start =
    let main = Array.init (b.cells + 2) (fun _ -> frontier ())
    and temp = Array.init (b.cells + 2) (fun _ -> frontier ()) in
    let split src dst keep =
      dst.len <- 0;
      for s = 0 to src.len - 1 do
        if keep src.fs.(s) then push dst src.ids.(s) src.fs.(s) src.ws.(s)
      done
    in
    let rec action d m k bit =
      let src = main.(d) and dst = main.(d + 1) and tmp = temp.(d + 1) in
      let vf =
        if b.abrupt then begin
          split src tmp (fun f -> f land bit <> 0);
          if tmp.len = 0 then 0.
          else
            let term = respond m tmp dst in
            term +. if dst.len = 0 then 0. else decide (d + 1) m (k lor bit)
        end
        else begin
          split src dst (fun f -> f land bit <> 0);
          if dst.len > 0 then decide (d + 1) m (k lor bit) else 0.
        end
      in
      let m' = m lor bit in
      if b.won.(m') then begin
        let v = ref vf in
        for s = 0 to src.len - 1 do
          if src.fs.(s) land bit = 0 then v := !v +. src.ws.(s)
        done;
        !v
      end
      else begin
        split src tmp (fun f -> f land bit = 0 && b.size.(f lor m') < b.cells);
        if tmp.len = 0 then vf
        else
          let term = respond m' tmp dst in
          vf +. term +. if dst.len = 0 then 0. else decide (d + 1) m' k
      end
    and decide d m k =
      let best = ref Float.neg_infinity
      and rest = ref (full b land lnot (m lor k)) in
      while !rest <> 0 do
        let bit = !rest land - !rest in
        rest := !rest lxor bit;
        best := Float.max !best (action d m k bit)
      done;
      !best
    in
    fun bit ->
      let q = main.(0) in
      q.len <- 0;
      for s = 0 to start.len - 1 do
        push q start.ids.(s) start.fs.(s) start.ws.(s)
      done;
      action 0 0 0 bit
  in
  let top start =
    let acts = Array.of_list (List.map (fun c -> 1 lsl c) (cells (full b))) in
    let n = Array.length acts in
    let vals = Array.make n 0. in
    let work d () =
      let run = solve start and j = ref d in
      while !j < n do
        vals.(!j) <- run acts.(!j);
        j := !j + domains
      done
    in
    let spawned =
      List.init (min domains n - 1) (fun d -> Domain.spawn (work (d + 1)))
    in
    work 0 ();
    List.iter Domain.join spawned;
    Array.fold_left Float.max Float.neg_infinity vals
  in
  let root = frontier () in
  push root 0 0 1.;
  if p = 0 then top root
  else
    let start = frontier () in
    let term = respond 0 root start in
    term +. if start.len = 0 then 0. else top start

let nash_conv ?domains b pi =
  best_response ?domains b pi 0 +. best_response ?domains b pi 1

let exploitability ?domains b pi = nash_conv ?domains b pi /. 2.
