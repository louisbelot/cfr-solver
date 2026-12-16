open Figgie
module A = Figgie_abs

type continuation = Passive | Profile

type config = {
  samples : int;
  proposals : int;
  retries : int;
  grid : int array;
  continuation : continuation;
}

let default =
  {
    samples = 16;
    proposals = 256;
    retries = 4;
    grid = [| 1; 2; 3; 4; 5; 6; 7; 8; 10; 12; 14; 16; 18; 20; 23; 26; 30 |];
    continuation = Passive;
  }

type observation = {
  seat : int;
  before : int;
  sizes : int array;
  bids : quote option array;
  offers : quote option array;
  round : int;
  move : action;
}

type stats = {
  mutable decisions : int;
  mutable passes : int;
  mutable quotes : int;
  mutable takes : int;
  mutable blind : int;
}

let fresh () = { decisions = 0; passes = 0; quotes = 0; takes = 0; blind = 0 }

let merge a b =
  {
    decisions = a.decisions + b.decisions;
    passes = a.passes + b.passes;
    quotes = a.quotes + b.quotes;
    takes = a.takes + b.takes;
    blind = a.blind + b.blind;
  }

let candidates grid (g : t) me ~close =
  let out = ref [] in
  let push a = out := a :: !out in
  let cash = g.cash.(me) in
  Array.iteri
    (fun i s ->
      let held = g.hands.(me).(i) in
      (match g.offers.(i) with
      | Some o when o.who <> me && o.px <= cash -> push (Buy s)
      | _ -> ());
      (match g.bids.(i) with
      | Some b when b.who <> me && held > 0 -> push (Sell s)
      | _ -> ());
      if not close then begin
        let lo = match g.bids.(i) with Some b -> b.px | None -> 0 in
        let hi = match g.offers.(i) with Some o -> o.px | None -> max_int in
        let prices =
          Array.append grid [| lo + 1; hi - 1 |]
          |> Array.to_list
          |> List.filter (fun px -> px > lo && px < hi && px >= 1)
          |> List.sort_uniq compare
        in
        List.iter (fun px -> if px <= cash then push (Bid (s, px))) prices;
        if held > 0 then List.iter (fun px -> push (Offer (s, px))) prices
      end)
    suits;
  Array.of_list (Pass :: List.rev !out)

let apply hands (tr : trade) =
  let s = index tr.suit in
  hands.(tr.seller).(s) <- hands.(tr.seller).(s) - 1;
  hands.(tr.buyer).(s) <- hands.(tr.buyer).(s) + 1;
  hands.(tr.seller).(s) >= 0

let propose rng ~players ~me dealt post =
  let deck = decks.(Rng.draw rng post) in
  let cards =
    Array.concat
      (List.init 4 (fun s -> Array.make ((counts deck).(s) - dealt.(s)) s))
  in
  for i = Array.length cards - 1 downto 1 do
    let j = Rng.int rng (i + 1) in
    let x = cards.(i) in
    cards.(i) <- cards.(j);
    cards.(j) <- x
  done;
  let per = Array.length cards / (players - 1) in
  let hands = Array.make_matrix players 4 0 in
  hands.(me) <- Array.copy dealt;
  Array.iteri
    (fun k s ->
      let p = k / per in
      let p = if p >= me then p + 1 else p in
      hands.(p).(s) <- hands.(p).(s) + 1)
    cards;
  (deck, hands)

let likelihood rules policy dealt ~offers trades obs =
  let backed hands =
    Array.for_all Fun.id
      (Array.mapi
         (fun i q ->
           match q with
           | Some (q : quote) -> hands.(q.who).(i) > 0
           | None -> true)
         offers)
  in
  let hands = Array.map Array.copy dealt in
  let rec go k hist w trades obs =
    match (obs, trades) with
    | o :: rest, _ when k = o.before ->
        let sp =
          A.situation rules ~seat:o.seat ~dealt:dealt.(o.seat)
            ~hand:hands.(o.seat) ~trades:hist ~sizes:o.sizes ~bids:o.bids
            ~offers:o.offers ~round:o.round
        in
        let probs = policy sp.key (Array.length sp.labels) in
        let p = ref 0. in
        Array.iteri
          (fun a m -> if m = o.move then p := !p +. probs.(a))
          sp.moves;
        go k hist (w *. !p) trades rest
    | _, tr :: tl ->
        if apply hands tr then go (k + 1) (tr :: hist) w tl obs else None
    | [], [] -> if backed hands then Some (w, hands) else None
    | _ :: _, [] -> invalid_arg "Figgie_lbr: observation after the last trade"
  in
  go 0 [] 1. trades obs

let worlds cfg rules policy rng ~me (g : t) dealt round order pos obs =
  let players = rules.A.players in
  let post = posterior dealt.(me) in
  let trades = List.rev g.trades and obs = List.rev obs in
  let found = ref [] and tries = ref 0 in
  while
    !tries < cfg.retries
    && not (List.exists (fun (w, _, _, _) -> w > 0.) !found)
  do
    incr tries;
    for _ = 1 to cfg.proposals do
      let deck, d = propose rng ~players ~me dealt.(me) post in
      match likelihood rules policy d ~offers:g.offers trades obs with
      | Some (w, hands) -> found := (w, deck, d, hands) :: !found
      | None -> ()
    done
  done;
  match !found with
  | [] -> None
  | found ->
      let found = Array.of_list found in
      let w = Array.map (fun (w, _, _, _) -> w) found in
      let blind = Array.for_all (fun x -> x = 0.) w in
      let w = if blind then Array.make (Array.length w) 1. else w in
      let world (_, deck, d, hands) =
        A.Turn
          { g = { (copy g) with deck; hands }; dealt = d; round; order; pos }
      in
      Some
        (blind, Array.init cfg.samples (fun _ -> world found.(Rng.draw rng w)))

let rec rollout cont rules policy me rng st =
  match A.step rules st with
  | A.Over u -> u.(me)
  | Draw f -> rollout cont rules policy me rng (f rng)
  | Move { seat; _ } when seat = me && cont = Passive ->
      rollout cont rules policy me rng (A.advance rules st Pass)
  | Move { seat; g; dealt; round } ->
      let sp = A.spot_at rules ~seat g dealt round in
      let k = Array.length sp.labels in
      let move = sp.moves.(Rng.pick rng (policy sp.key k) 0 k) in
      rollout cont rules policy me rng (A.advance rules st move)

let choose cfg rules policy rng stats ~me st obs =
  match st with
  | A.Turn { g; dealt; round; order; pos } -> (
      let cands = candidates cfg.grid g me ~close:(A.closing rules round) in
      match
        if Array.length cands = 1 then None
        else worlds cfg rules policy rng ~me g dealt round order pos obs
      with
      | None -> Pass
      | Some (blind, ws) ->
          if blind then stats.blind <- stats.blind + 1;
          let seeds = Array.map (fun _ -> Rng.bits rng) ws in
          let value a =
            let v = ref 0. in
            Array.iteri
              (fun j w ->
                v :=
                  !v
                  +. rollout cfg.continuation rules policy me
                       (Rng.make seeds.(j))
                       (A.advance rules w a))
              ws;
            !v
          in
          let best = ref 0 and top = ref (value cands.(0)) in
          for a = 1 to Array.length cands - 1 do
            let v = value cands.(a) in
            if v > !top then begin
              best := a;
              top := v
            end
          done;
          cands.(!best))
  | A.Deal | Between _ | Quiet _ -> invalid_arg "Figgie_lbr.choose: not a turn"

let play ?(stats = fresh ()) cfg rules policy rng =
  let think = Rng.split (Rng.copy rng) in
  let me = 0 in
  let rec go st obs =
    match A.step rules st with
    | A.Over u -> u.(me)
    | Draw f -> go (f rng) obs
    | Move { seat; _ } when seat = me ->
        let move = choose cfg rules policy think stats ~me st obs in
        stats.decisions <- stats.decisions + 1;
        (match move with
        | Pass -> stats.passes <- stats.passes + 1
        | Bid _ | Offer _ -> stats.quotes <- stats.quotes + 1
        | Buy _ | Sell _ -> stats.takes <- stats.takes + 1);
        go (A.advance rules st move) obs
    | Move { seat; g; dealt; round } ->
        let sp = A.spot_at rules ~seat g dealt round in
        let k = Array.length sp.labels in
        let move = sp.moves.(Rng.pick rng (policy sp.key k) 0 k) in
        let o =
          {
            seat;
            before = List.length g.trades;
            sizes = A.sizes g;
            bids = Array.copy g.bids;
            offers = Array.copy g.offers;
            round;
            move;
          }
        in
        go (A.advance rules st move) (o :: obs)
  in
  go A.Deal []

let selfplay rules policy rng = rollout Profile rules policy 0 rng A.Deal

type result = { lbr : float array; base : float array; stats : stats }

let evaluate ?domains cfg rules policy ~games ~seed =
  A.check rules;
  let one i =
    let rng () = Rng.make ((1_000_003 * seed) + i) in
    let stats = fresh () in
    let v = play ~stats cfg rules policy (rng ()) in
    (v, selfplay rules policy (rng ()), stats)
  in
  let r = Pool.map ?domains one (Array.init games Fun.id) in
  {
    lbr = Array.map (fun (v, _, _) -> v) r;
    base = Array.map (fun (_, b, _) -> b) r;
    stats = Array.fold_left (fun a (_, _, s) -> merge a s) (fresh ()) r;
  }
