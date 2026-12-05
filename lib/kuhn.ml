type card = J | Q | K
type move = Pass | Bet
type history = Deal | Play of { cards : card * card; moves : move list }

let name = "kuhn"
let root = Deal
let rank = function J -> 0 | Q -> 1 | K -> 2
let card_to_string = function J -> "J" | Q -> "Q" | K -> "K"
let move_to_string = function Pass -> "p" | Bet -> "b"
let deals = [ (J, Q); (J, K); (Q, J); (Q, K); (K, J); (K, Q) ]
let showdown (c0, c1) stake = if rank c0 > rank c1 then stake else -.stake

let node = function
  | Deal ->
      Game.Chance
        (List.map (fun cards -> (1. /. 6., Play { cards; moves = [] })) deals)
  | Play { cards; moves } -> (
      match moves with
      | [ Pass; Pass ] -> Game.Terminal (showdown cards 1.)
      | [ Bet; Pass ] -> Terminal 1.
      | [ Pass; Bet; Pass ] -> Terminal (-1.)
      | [ Bet; Bet ] | [ Pass; Bet; Bet ] -> Terminal (showdown cards 2.)
      | _ ->
          let player = if List.length moves mod 2 = 0 then Game.P0 else P1 in
          let card = match player with P0 -> fst cards | P1 -> snd cards in
          let infoset =
            card_to_string card
            ^ String.concat "" (List.map move_to_string moves)
          in
          let child m =
            (move_to_string m, Play { cards; moves = moves @ [ m ] })
          in
          Decision { player; infoset; actions = [ child Pass; child Bet ] })

let equilibrium alpha =
  if not (alpha >= 0. && alpha <= 1. /. 3.) then
    invalid_arg "Kuhn.equilibrium: alpha must be in [0, 1/3]";
  let third = 1. /. 3. in
  List.fold_left
    (fun s (key, bet) ->
      Strategy.add key ~actions:[| "p"; "b" |] ~probs:[| 1. -. bet; bet |] s)
    Strategy.empty
    [
      ("J", alpha);
      ("Q", 0.);
      ("K", 3. *. alpha);
      ("Jpb", 0.);
      ("Qpb", alpha +. third);
      ("Kpb", 1.);
      ("Jp", third);
      ("Qp", 0.);
      ("Kp", 1.);
      ("Jb", 0.);
      ("Qb", third);
      ("Kb", 1.);
    ]

let observation player = function
  | Deal -> ""
  | Play { cards = c0, c1; _ } -> (
      match player with Game.P0 -> card_to_string c0 | P1 -> card_to_string c1)

let public = function
  | Deal -> ""
  | Play { moves; _ } -> String.concat "" (List.map move_to_string moves)
