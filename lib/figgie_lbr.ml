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
