type t = {
  n : int;
  prow : int array;
  pcol : int array;
  diag : float array;
  ucol : int array array;
  uval : float array array;
  lrow : int array array;
  lval : float array array;
}

let threshold = 0.1
let drop = 1e-14
let tiny = 1e-11
let search = 4

exception Singular

type lists = { head : int array; next : int array; prev : int array }

let lists n =
  {
    head = Array.make (n + 1) (-1);
    next = Array.make n (-1);
    prev = Array.make n (-1);
  }

let unlink l count j =
  let p = l.prev.(j) and n = l.next.(j) in
  if p >= 0 then l.next.(p) <- n else l.head.(count) <- n;
  if n >= 0 then l.prev.(n) <- p

let link l count j =
  l.prev.(j) <- -1;
  l.next.(j) <- l.head.(count);
  if l.head.(count) >= 0 then l.prev.(l.head.(count)) <- j;
  l.head.(count) <- j

type work = {
  rcol : int array array;
  rval : float array array;
  rlen : int array;
  cidx : int array array;
  clen : int array;
  rows : lists;
  cols : lists;
  live : bool array;
  spot : int array;
}

let grow a len x =
  if len < Array.length a then a
  else
    let b = Array.make (max 4 (2 * len)) x in
    Array.blit a 0 b 0 len;
    b

let row_count w i c =
  unlink w.rows w.rlen.(i) i;
  w.rlen.(i) <- c;
  link w.rows c i

let col_count w j c =
  if w.live.(j) then unlink w.cols w.clen.(j) j;
  w.clen.(j) <- c;
  if w.live.(j) then link w.cols c j

let add w i j v =
  let n = w.rlen.(i) in
  w.rcol.(i) <- grow w.rcol.(i) n 0;
  w.rval.(i) <- grow w.rval.(i) n 0.;
  w.rcol.(i).(n) <- j;
  w.rval.(i).(n) <- v;
  row_count w i (n + 1);
  let m = w.clen.(j) in
  w.cidx.(j) <- grow w.cidx.(j) m 0;
  w.cidx.(j).(m) <- i;
  col_count w j (m + 1)

let col_remove w j i =
  let c = w.cidx.(j) and m = w.clen.(j) in
  let k = ref 0 in
  while c.(!k) <> i do
    incr k
  done;
  c.(!k) <- c.(m - 1);
  col_count w j (m - 1)

let row_remove w i k =
  let n = w.rlen.(i) in
  w.rcol.(i).(k) <- w.rcol.(i).(n - 1);
  w.rval.(i).(k) <- w.rval.(i).(n - 1);
  row_count w i (n - 1)

let find w i j =
  let c = w.rcol.(i) in
  let k = ref 0 in
  while c.(!k) <> j do
    incr k
  done;
  !k

let entry w i j = w.rval.(i).(find w i j)

let colmax w j =
  let m = ref 0. in
  for k = 0 to w.clen.(j) - 1 do
    m := Float.max !m (Float.abs (entry w w.cidx.(j).(k) j))
  done;
  !m

let choose n w =
  if w.cols.head.(0) >= 0 then raise Singular;
  let best = ref (-1, -1) and cost = ref max_int in
  (try
     let i = ref w.rows.head.(1) and tries = ref 0 in
     while !i >= 0 && !tries < search do
       let j = w.rcol.(!i).(0) in
       if Float.abs w.rval.(!i).(0) >= threshold *. colmax w j then begin
         best := (!i, j);
         cost := 0;
         raise Exit
       end;
       incr tries;
       i := w.rows.next.(!i)
     done;
     let seen = ref 0 in
     for c = 1 to n do
       if !seen >= search || (!cost < max_int && !cost <= (c - 1) * (c - 1))
       then raise Exit;
       let j = ref w.cols.head.(c) in
       while !j >= 0 do
         let big = colmax w !j in
         if big < tiny then raise Singular;
         let found = ref false in
         for k = 0 to c - 1 do
           let i = w.cidx.(!j).(k) in
           if Float.abs (entry w i !j) >= threshold *. big then begin
             found := true;
             let m = (w.rlen.(i) - 1) * (c - 1) in
             if m < !cost then begin
               best := (i, !j);
               cost := m
             end
           end
         done;
         if !found then incr seen;
         if !cost = 0 then raise Exit;
         j := w.cols.next.(!j)
       done
     done
   with Exit -> ());
  if fst !best < 0 then raise Singular;
  !best

let factor n columns =
  let w =
    {
      rcol = Array.make n [||];
      rval = Array.make n [||];
      rlen = Array.make n 0;
      cidx = Array.make n [||];
      clen = Array.make n 0;
      rows = lists n;
      cols = lists n;
      live = Array.make n true;
      spot = Array.make n (-1);
    }
  in
  for i = 0 to n - 1 do
    link w.rows 0 i;
    link w.cols 0 i
  done;
  let acc = Array.make n 0. in
  Array.iteri
    (fun j col ->
      List.iter (fun (i, v) -> acc.(i) <- acc.(i) +. v) col;
      List.iter
        (fun (i, _) ->
          if acc.(i) <> 0. then begin
            if Float.abs acc.(i) >= drop then add w i j acc.(i);
            acc.(i) <- 0.
          end)
        col)
    columns;
  let prow = Array.make n 0 and pcol = Array.make n 0 in
  let diag = Array.make n 0. in
  let ucol = Array.make n [||] and uval = Array.make n [||] in
  let lrow = Array.make n [||] and lval = Array.make n [||] in
  try
    for k = 0 to n - 1 do
      let i, j = choose n w in
      let len = w.rlen.(i) in
      let p = entry w i j in
      let row =
        Array.init len (fun a -> (w.rcol.(i).(a), w.rval.(i).(a)))
        |> Array.to_list
        |> List.filter (fun (c, _) -> c <> j)
        |> Array.of_list
      in
      let others =
        Array.to_list (Array.sub w.cidx.(j) 0 w.clen.(j))
        |> List.filter (fun r -> r <> i)
      in
      Array.iter (fun (c, _) -> col_remove w c i) row;
      unlink w.cols w.clen.(j) j;
      w.live.(j) <- false;
      unlink w.rows len i;
      w.rlen.(i) <- 0;
      let mults =
        List.map
          (fun r ->
            let l = entry w r j /. p in
            row_remove w r (find w r j);
            for a = 0 to w.rlen.(r) - 1 do
              w.spot.(w.rcol.(r).(a)) <- a
            done;
            Array.iter
              (fun (c, v) ->
                let a = w.spot.(c) in
                if a >= 0 then w.rval.(r).(a) <- w.rval.(r).(a) -. (l *. v)
                else add w r c (-.l *. v))
              row;
            for a = 0 to w.rlen.(r) - 1 do
              w.spot.(w.rcol.(r).(a)) <- -1
            done;
            let a = ref 0 in
            while !a < w.rlen.(r) do
              if Float.abs w.rval.(r).(!a) < drop then begin
                col_remove w w.rcol.(r).(!a) r;
                row_remove w r !a
              end
              else incr a
            done;
            (r, l))
          others
      in
      prow.(k) <- i;
      pcol.(k) <- j;
      diag.(k) <- p;
      ucol.(k) <- Array.map fst row;
      uval.(k) <- Array.map snd row;
      lrow.(k) <- Array.of_list (List.map fst mults);
      lval.(k) <- Array.of_list (List.map snd mults)
    done;
    Some { n; prow; pcol; diag; ucol; uval; lrow; lval }
  with Singular -> None

let solve t b =
  let w = Array.copy b in
  for k = 0 to t.n - 1 do
    let v = w.(t.prow.(k)) in
    if v <> 0. then begin
      let rs = t.lrow.(k) and ls = t.lval.(k) in
      for a = 0 to Array.length rs - 1 do
        let r = rs.(a) in
        w.(r) <- w.(r) -. (ls.(a) *. v)
      done
    end
  done;
  let x = Array.make t.n 0. in
  for k = t.n - 1 downto 0 do
    let cs = t.ucol.(k) and us = t.uval.(k) in
    let s = ref w.(t.prow.(k)) in
    for a = 0 to Array.length cs - 1 do
      s := !s -. (us.(a) *. x.(cs.(a)))
    done;
    x.(t.pcol.(k)) <- !s /. t.diag.(k)
  done;
  x

let solve_t t c =
  let acc = Array.make t.n 0. and y = Array.make t.n 0. in
  for k = 0 to t.n - 1 do
    let j = t.pcol.(k) in
    let z = (c.(j) -. acc.(j)) /. t.diag.(k) in
    y.(t.prow.(k)) <- z;
    if z <> 0. then begin
      let cs = t.ucol.(k) and us = t.uval.(k) in
      for a = 0 to Array.length cs - 1 do
        let c = cs.(a) in
        acc.(c) <- acc.(c) +. (us.(a) *. z)
      done
    end
  done;
  for k = t.n - 1 downto 0 do
    let p = t.prow.(k) in
    let rs = t.lrow.(k) and ls = t.lval.(k) in
    let s = ref y.(p) in
    for a = 0 to Array.length rs - 1 do
      let r = rs.(a) in
      if y.(r) <> 0. then s := !s -. (ls.(a) *. y.(r))
    done;
    y.(p) <- !s
  done;
  y

let nonzeros t =
  Array.fold_left (fun a u -> a + Array.length u) t.n t.ucol
  + Array.fold_left (fun a l -> a + Array.length l) 0 t.lrow
