open Figgie

type quoting = Value | Book

type abstraction = {
  name : string;
  cuts : float array;
  band : float;
  quoting : quoting;
  scoop : bool;
}

let coarse =
  {
    name = "coarse";
    cuts = [| 0.5; 0.75; 0.95 |];
    band = 0.;
    quoting = Value;
    scoop = false;
  }

let fine =
  {
    coarse with
    name = "fine";
    cuts = [| 0.4; 0.5; 0.6; 0.7; 0.8; 0.9; 0.97 |];
    band = 4.;
  }

let book = { coarse with name = "book"; quoting = Book }
let scoop = { coarse with name = "scoop"; scoop = true }
let full = { fine with name = "full"; quoting = Book; scoop = true }
let abstractions = [ coarse; fine; book; scoop; full ]

type spot = { key : string; labels : string array; moves : action array }

let bucket cuts p =
  Array.fold_left (fun n c -> if p >= c then n + 1 else n) 0 cuts

let argmax a =
  let j = ref 0 in
  Array.iteri (fun i x -> if x > a.(!j) then j := i) a;
  !j

let price f v = max 1 (int_of_float (Float.round (f *. v)))

let between a b =
  max 1 (int_of_float (Float.round ((float_of_int a +. b) /. 2.)))

type values = { g : int; pg : float; bv : float Lazy.t array; sv : float array }

let evaluate dealt seen hand others =
  let post = posterior ~seen dealt in
  let probs = goal_probs post in
  let g = argmax probs in
  {
    g;
    pg = probs.(g);
    bv = Array.map (fun s -> lazy (buy_value post hand others s)) suits;
    sv =
      Array.mapi
        (fun i n -> if n > 0 then sell_value post hand others suits.(i) else 0.)
        hand;
  }

let cache = Domain.DLS.new_key (fun () -> Hashtbl.create 4096)

let values ~dealt ~seen ~hand ~others =
  let key = pack [ dealt; seen; hand; others ] in
  let tbl = Domain.DLS.get cache in
  match Hashtbl.find_opt tbl key with
  | Some v -> v
  | None ->
      let v = evaluate dealt seen hand others in
      if Hashtbl.length tbl >= 1 lsl 20 then Hashtbl.reset tbl;
      Hashtbl.add tbl key v;
      v

let digits = "0123456789abcdefghijklmnopqrstuvwxyz"
let max_rounds = String.length digits - 2

let richest pick quotes me =
  let best = ref None in
  Array.iteri
    (fun i q ->
      match (q, pick i) with
      | Some (q : quote), Some value when q.who <> me -> (
          let edge = value q.px in
          match !best with
          | _ when edge <= 0. -> ()
          | Some (_, e) when e >= edge -> ()
          | _ -> best := Some (suits.(i), edge))
      | _ -> ())
    quotes;
  Option.map fst !best

let spot ?(abs = coarse) ~dealt ~seen ~hand ~others ~bids ~offers ~me ~phase ()
    =
  let v = values ~dealt ~seen ~hand ~others in
  let g = v.g in
  let s = suits.(g) and held = hand.(g) in
  let bv = Lazy.force v.bv.(g) and sv_g = v.sv.(g) in
  let bid =
    match bids.(g) with
    | None -> 0
    | Some q when q.who = me -> 1
    | Some q -> if held > 0 && float_of_int q.px >= sv_g then 3 else 2
  in
  let offer =
    match offers.(g) with
    | None -> 0
    | Some q when q.who = me -> 1
    | Some q -> if float_of_int q.px <= bv then 3 else 2
  in
  let junk =
    richest
      (fun i ->
        if i <> g && hand.(i) > 0 then
          Some (fun px -> float_of_int px -. v.sv.(i))
        else None)
      bids me
  in
  let scooped =
    if abs.scoop then
      richest
        (fun i ->
          if i <> g then Some (fun px -> Lazy.force v.bv.(i) -. float_of_int px)
          else None)
        offers me
    else None
  in
  let quotes =
    match abs.quoting with
    | Value ->
        [ ("bid-lo", Bid (s, price 0.6 bv)); ("bid-hi", Bid (s, price 0.9 bv)) ]
        @
        if held > 0 then
          [
            ("offer-lo", Offer (s, price 1.1 sv_g));
            ("offer-hi", Offer (s, price 1.4 sv_g));
          ]
        else []
    | Book ->
        let step, mid =
          match bids.(g) with
          | None -> (price 0.6 bv, price 0.9 bv)
          | Some q -> (q.px + 1, max (q.px + 1) (between q.px bv))
        in
        [ ("bid-step", Bid (s, step)); ("bid-mid", Bid (s, mid)) ]
        @
        if held > 0 then
          let step, mid =
            match offers.(g) with
            | None -> (price 1.4 sv_g, price 1.1 sv_g)
            | Some q ->
                (max 1 (q.px - 1), min (max 1 (q.px - 1)) (between q.px sv_g))
          in
          [ ("offer-step", Offer (s, step)); ("offer-mid", Offer (s, mid)) ]
        else []
  in
  let moves =
    (("pass", Pass) :: quotes)
    @ (if offer >= 2 then [ ("lift", Buy s) ] else [])
    @ (if bid >= 2 && held > 0 then [ ("hit", Sell s) ] else [])
    @ (match junk with Some j -> [ ("dump", Sell j) ] | None -> [])
    @ match scooped with Some j -> [ ("scoop", Buy j) ] | None -> []
  in
  let flag o = if Option.is_some o then 1 else 0 in
  let key =
    Printf.sprintf "%c%d%d%d%d%d%s%s" digits.[phase] (bucket abs.cuts v.pg)
      (min held 5) bid offer (flag junk)
      (if abs.band > 0. then
         string_of_int (min 9 (int_of_float (bv /. abs.band)))
       else "")
      (if abs.scoop then string_of_int (flag scooped) else "")
  in
  {
    key;
    labels = Array.of_list (List.map fst moves);
    moves = Array.of_list (List.map snd moves);
  }

let quotes = function Bid _ | Offer _ -> true | _ -> false

let restrict sp =
  let keep =
    List.filter
      (fun a -> not (quotes sp.moves.(a)))
      (List.init (Array.length sp.moves) Fun.id)
  in
  {
    sp with
    labels = Array.of_list (List.map (Array.get sp.labels) keep);
    moves = Array.of_list (List.map (Array.get sp.moves) keep);
  }

let seen_cards ~players ~seat dealt trades =
  let c = tally ~players ~seat dealt in
  List.iter (observe c) (List.rev trades);
  seen c

let others sizes me =
  Array.of_list (List.filteri (fun p _ -> p <> me) (Array.to_list sizes))

type pace = Clock | Events

type rules = {
  players : int;
  rounds : int;
  pace : pace;
  abstraction : abstraction;
}

type state =
  | Deal
  | Between of { g : t; dealt : int array array; round : int }
  | Turn of {
      g : t;
      dealt : int array array;
      round : int;
      order : int array;
      pos : int;
    }
  | Quiet of t

type step =
  | Over of float array
  | Draw of (Rng.t -> state)
  | Move of { seat : int; g : t; dealt : int array array; round : int }

let check r =
  if r.players < 4 || r.players > 5 then
    invalid_arg "Figgie_abs: 4 or 5 players";
  if r.rounds < 1 then invalid_arg "Figgie_abs: rounds must be positive";
  if r.rounds > max_rounds then
    invalid_arg (Printf.sprintf "Figgie_abs: at most %d rounds" max_rounds)

let final r = match r.pace with Clock -> r.rounds | Events -> r.rounds + 1
let closing r round = r.pace = Events && round = r.rounds

let shuffle rng n =
  let order = Array.init n Fun.id in
  for i = n - 1 downto 1 do
    let j = Rng.int rng (i + 1) in
    let x = order.(i) in
    order.(i) <- order.(j);
    order.(j) <- x
  done;
  order

let step r = function
  | Deal ->
      Draw
        (fun rng ->
          let deck, hands = deal rng ~players:r.players in
          Between { g = create deck hands; dealt = hands; round = 0 })
  | Quiet g -> Over (pnl g)
  | Between { g; round; _ } when round = final r -> Over (pnl g)
  | Between { g; dealt; round } ->
      Draw
        (fun rng ->
          Turn { g; dealt; round; order = shuffle rng r.players; pos = 0 })
  | Turn { g; dealt; round; order; pos } ->
      Move { seat = order.(pos); g; dealt; round }

let advance r st move =
  match st with
  | Turn { g; dealt; round; order; pos } -> (
      let p = order.(pos) in
      let close = closing r round in
      let move = if close && quotes move then Pass else move in
      let g = copy g in
      g.tick <- round;
      let before = g.events in
      ignore (act g p move);
      let last = pos + 1 = r.players in
      match r.pace with
      | Clock when last -> Between { g; dealt; round = round + 1 }
      | Events when g.events > before && not close ->
          Between { g; dealt; round = round + 1 }
      | Events when last -> Quiet g
      | Clock | Events -> Turn { g; dealt; round; order; pos = pos + 1 })
  | Deal | Between _ | Quiet _ -> invalid_arg "Figgie_abs.advance: not a turn"

let sizes (g : t) = Array.map (Array.fold_left ( + ) 0) g.hands

let situation r ~seat ~dealt ~hand ~trades ~sizes ~bids ~offers ~round =
  let sp =
    spot ~abs:r.abstraction ~dealt
      ~seen:(seen_cards ~players:r.players ~seat dealt trades)
      ~hand ~others:(others sizes seat) ~bids ~offers ~me:seat ~phase:round ()
  in
  if closing r round then restrict sp else sp

let spot_at r ~seat (g : t) dealt round =
  situation r ~seat ~dealt:dealt.(seat) ~hand:g.hands.(seat) ~trades:g.trades
    ~sizes:(sizes g) ~bids:g.bids ~offers:g.offers ~round

module type CONFIG = sig
  val rules : rules
end

module Core
    (C : CONFIG)
    (F : sig
      val tag : string
      val bot : int -> Figgie.bot option
    end) =
struct
  type nonrec state = state

  let r = C.rules
  let () = check r

  let name =
    Printf.sprintf "figgie-%dp-%d%s%s%s" r.players r.rounds
      (match r.pace with Clock -> "r" | Events -> "e")
      (if r.abstraction.name = coarse.name then "" else "-" ^ r.abstraction.name)
      F.tag

  let players = r.players
  let root = Deal

  let node st =
    match step r st with
    | Over u -> Lazy_mccfr.Terminal u
    | Draw f -> Chance f
    | Move { seat; g; dealt; round } -> (
        match F.bot seat with
        | Some b ->
            Chance
              (fun rng ->
                advance r st
                  (b.make rng ~players ~seat dealt.(seat)
                     (view g seat ~ticks:(final r))))
        | None ->
            let sp = spot_at r ~seat g dealt round in
            Decision
              {
                player = seat;
                infoset = sp.key;
                actions = sp.labels;
                next = (fun a -> advance r st sp.moves.(a));
              })
end

module Make (C : CONFIG) =
  Core
    (C)
    (struct
      let tag = ""
      let bot _ = None
    end)

module type FIELD = sig
  include CONFIG

  val field : Figgie.bot array
end

module Against (C : FIELD) =
  Core
    (C)
    (struct
      let () =
        if Array.length C.field <> C.rules.players - 1 then
          invalid_arg "Figgie_abs.Against: one bot per other seat"

      let tag = "-field"
      let bot p = if p = 0 then None else Some C.field.(p - 1)
    end)

let bot ?(abs = coarse) ~name ~pace ~rounds policy =
  let make rng ~players ~seat dealt =
    let c = tally ~players ~seat dealt in
    let processed = ref 0 and last = ref (-1) in
    fun (v : view) ->
      let n = List.length v.trades in
      if n <> !processed then begin
        List.filteri (fun i _ -> i < n - !processed) v.trades
        |> List.rev
        |> List.iter (observe c);
        processed := n
      end;
      let decide phase =
        let sp =
          spot ~abs ~dealt ~seen:(seen c) ~hand:v.hand
            ~others:(others v.sizes v.me) ~bids:v.bids ~offers:v.offers ~me:v.me
            ~phase ()
        in
        let k = Array.length sp.labels in
        sp.moves.(Rng.pick rng (policy sp.key k) 0 k)
      in
      match pace with
      | Clock ->
          let phase = v.tick * rounds / v.ticks in
          if v.tick > 0 && (v.tick - 1) * rounds / v.ticks = phase then Pass
          else decide phase
      | Events when v.events = !last -> Pass
      | Events ->
          last := v.events;
          decide (min v.events (rounds - 1))
  in
  { name; make }
