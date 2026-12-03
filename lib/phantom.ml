type board = {
  name : string;
  cells : int;
  lines : int array;
  won : bool array;
  size : int array;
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
  { name; cells; lines; won; size = Array.init (1 lsl cells) popcount }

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
    Next
      {
        st with
        known = st.known lor bit;
        seq = (st.seq * base b) + (2 * c) + 2;
      }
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
  let stamp = Array.make (1 lsl b.cells) 0 and clock = ref 0 in
  let respond m fs =
    incr clock;
    List.fold_left
      (fun acc f ->
        List.fold_left
          (fun acc c ->
            let g = f lor (1 lsl c) in
            if b.won.(g) || b.size.(g lor m) = b.cells || stamp.(g) = !clock
            then acc
            else begin
              stamp.(g) <- !clock;
              g :: acc
            end)
          acc
          (cells (full b land lnot (f lor m))))
      [] fs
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
        let hit, miss = List.partition (fun f -> f land bit <> 0) fs in
        if hit <> [] then begin
          let child = decide m (k lor bit) hit ((seq * base b) + (2 * c) + 2) in
          !fail.(o + j) <- child
        end;
        match miss with
        | f :: _ ->
            let m' = m lor bit in
            if (not b.won.(m')) && b.size.(m' lor f) < b.cells then
              begin match respond m' miss with
              | [] -> ()
              | next ->
                  let child = decide m' k next ((seq * base b) + (2 * c) + 1) in
                  !succ.(o + j) <- child
              end
        | [] -> ())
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
