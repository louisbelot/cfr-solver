type failure = exn * Printexc.raw_backtrace
type task = { parties : int; job : int -> unit; closed : bool }

type t = {
  serial : Mutex.t;
  lock : Mutex.t;
  linger : float;
  task : task Atomic.t;
  pending : int Atomic.t;
  failure : failure option Atomic.t;
  mutable slots : unit Domain.t option array;
  mutable alive : bool array;
  mutable closed : bool;
}

let idle = { parties = 0; job = ignore; closed = false }

let create ?(linger = 0.01) () =
  if not (linger >= 0.) then invalid_arg "Pool.create: linger";
  {
    serial = Mutex.create ();
    lock = Mutex.create ();
    linger;
    task = Atomic.make idle;
    pending = Atomic.make 0;
    failure = Atomic.make None;
    slots = [||];
    alive = [||];
    closed = false;
  }

let attempt f j =
  match f j with
  | () -> None
  | exception e -> Some (e, Printexc.get_raw_backtrace ())

let spin t seen =
  let deadline = Unix.gettimeofday () +. t.linger in
  let rec go k =
    let task = Atomic.get t.task in
    if task != seen then task
    else if k land 255 = 0 && Unix.gettimeofday () > deadline then seen
    else begin
      Domain.cpu_relax ();
      go (k + 1)
    end
  in
  go 1

let rec wait t j seen =
  let task = spin t seen in
  if task != seen then start t j task
  else begin
    Mutex.lock t.lock;
    let task = Atomic.get t.task in
    if task == seen then t.alive.(j) <- false;
    Mutex.unlock t.lock;
    if task != seen then start t j task
  end

and start t j task =
  if not task.closed then begin
    if j < task.parties then begin
      (match attempt task.job j with
      | Some f -> ignore (Atomic.compare_and_set t.failure None (Some f))
      | None -> ());
      Atomic.decr t.pending
    end;
    wait t j task
  end

let workers t =
  Mutex.protect t.lock (fun () ->
      Array.fold_left (fun n a -> if a then n + 1 else n) 0 t.alive)

let grow t d =
  let have = Array.length t.slots in
  if have < d then begin
    t.slots <- Array.append t.slots (Array.make (d - have) None);
    t.alive <- Array.append t.alive (Array.make (d - have) false)
  end

let dispatch t d f =
  let task = { parties = d; job = f; closed = false } in
  Atomic.set t.failure None;
  Atomic.set t.pending (d - 1);
  Mutex.protect t.lock (fun () ->
      grow t d;
      let seen = Atomic.get t.task in
      for j = 1 to d - 1 do
        if not t.alive.(j) then begin
          Option.iter Domain.join t.slots.(j);
          t.slots.(j) <- None;
          t.slots.(j) <- Some (Domain.spawn (fun () -> wait t j seen));
          t.alive.(j) <- true
        end
      done;
      Atomic.set t.task task);
  let mine = attempt f 0 in
  while Atomic.get t.pending > 0 do
    Domain.cpu_relax ()
  done;
  match (mine, Atomic.get t.failure) with
  | Some (e, bt), _ | None, Some (e, bt) -> Printexc.raise_with_backtrace e bt
  | None, None -> ()

let run t d f =
  if d < 1 then invalid_arg "Pool.run: domains must be positive";
  Mutex.protect t.serial (fun () ->
      if t.closed then invalid_arg "Pool.run: pool is shut down";
      if d = 1 then f 0 else dispatch t d f)

let stop t ~reopen =
  Mutex.protect t.serial (fun () ->
      Mutex.protect t.lock (fun () ->
          Atomic.set t.task { idle with closed = true });
      Array.iter (Option.iter Domain.join) t.slots;
      t.slots <- [||];
      t.alive <- [||];
      Atomic.set t.task idle;
      t.closed <- not reopen)

let shutdown t = stop t ~reopen:false
let release t = stop t ~reopen:true
let shared = Atomic.make None

let rec default () =
  match Atomic.get shared with
  | Some t -> t
  | None ->
      ignore (Atomic.compare_and_set shared None (Some (create ())));
      default ()

let map ?(domains = Domain.recommended_domain_count ()) f xs =
  let count = Array.length xs in
  let out = Array.make count None in
  let k = max 1 (min domains count) in
  run (default ()) k (fun j ->
      let i = ref j in
      while !i < count do
        out.(!i) <- Some (f xs.(!i));
        i := !i + k
      done);
  Array.map Option.get out
