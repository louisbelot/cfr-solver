type action = Fold | Call | Raise
type position = { first : action list; board : int option; bets : action list }

type node =
  | Decision of {
      id : int;
      player : Game.player;
      position : position;
      actions : action array;
      children : node array;
    }
  | Chance of { id : int; boards : node array }
  | Folded of { id : int; board : int option; payoff : float }
  | Showdown of { id : int; board : int; stake : float }
  | Leaf of { id : int; position : position; board : int; stake : float }

type t = { deck : Leduc.deck; root : node; size : int }

let start = { first = []; board = None; bets = [] }

let id = function
  | Decision { id; _ }
  | Chance { id; _ }
  | Folded { id; _ }
  | Showdown { id; _ }
  | Leaf { id; _ } ->
      id

let action_name = function Fold -> "f" | Call -> "c" | Raise -> "r"
let actions_name bets = String.concat "" (List.map action_name bets)
let player_of i = if i mod 2 = 0 then Game.P0 else P1

let committed size bets =
  let c = [| 0; 0 |] in
  List.iteri
    (fun i a ->
      let p = i mod 2 and level = max c.(0) c.(1) in
      match a with
      | Fold -> ()
      | Call -> c.(p) <- level
      | Raise -> c.(p) <- level + size)
    bets;
  c

let put first second p =
  let a = committed 2 first and b = committed 4 second in
  float_of_int (1 + a.(p) + b.(p))

let rounds pos =
  match pos.board with None -> (pos.bets, []) | Some _ -> (pos.first, pos.bets)

let stake pos =
  let first, second = rounds pos in
  put first second 0

let legal bets =
  let facing = match List.rev bets with Raise :: _ -> true | _ -> false in
  let raises = List.length (List.filter (( = ) Raise) bets) in
  Array.of_list
    ((if facing then [ Fold ] else [])
    @ [ Call ]
    @ if raises < 2 then [ Raise ] else [])

let build ?(limit = false) deck start =
  let next = ref 0 in
  let fresh () =
    let i = !next in
    incr next;
    i
  in
  let rec at pos =
    let id = fresh () in
    let n = List.length pos.bets in
    match List.rev pos.bets with
    | Fold :: _ ->
        let first, second = rounds pos in
        let payoff =
          match player_of (n - 1) with
          | Game.P0 -> -.put first second 0
          | P1 -> put first second 1
        in
        Folded { id; board = pos.board; payoff }
    | Call :: _ when n >= 2 -> (
        match pos.board with
        | Some board -> Showdown { id; board; stake = stake pos }
        | None ->
            let s = stake pos in
            let boards =
              Array.init deck.Leduc.ranks (fun board ->
                  let pos =
                    { first = pos.bets; board = Some board; bets = [] }
                  in
                  if limit then
                    Leaf { id = fresh (); position = pos; board; stake = s }
                  else at pos)
            in
            Chance { id; boards })
    | _ ->
        let actions = legal pos.bets in
        let children =
          Array.map (fun a -> at { pos with bets = pos.bets @ [ a ] }) actions
        in
        Decision { id; player = player_of n; position = pos; actions; children }
  in
  let root = at start in
  { deck; root; size = !next }

let deal (d : Leduc.deck) =
  Array.make d.ranks (float_of_int d.suits /. float_of_int (Leduc.cards d))

let pairs (d : Leduc.deck) board =
  let n = Leduc.cards d and s = d.suits in
  Array.init d.ranks (fun c0 ->
      Array.init d.ranks (fun c1 ->
          let same = if c0 = c1 then 1 else 0 in
          let w = float_of_int ((s - same) * n) /. float_of_int ((n - 1) * s) in
          match board with
          | None -> w
          | Some b ->
              let left =
                s - (if b = c0 then 1 else 0) - if b = c1 then 1 else 0
              in
              w *. float_of_int (max 0 left) /. float_of_int (n - 2)))

let strength board c = ((if c = board then 1 else 0) * 100) + c

let wins d board =
  let w = pairs d (Some board) in
  Array.init d.ranks (fun c0 ->
      Array.init d.ranks (fun c1 ->
          let s = compare (strength board c0) (strength board c1) in
          w.(c0).(c1) *. float_of_int s))

let key d pos c =
  match pos.board with
  | None -> Leduc.rank_name d c ^ ":" ^ actions_name pos.bets
  | Some b ->
      Leduc.rank_name d c ^ Leduc.rank_name d b ^ ":" ^ actions_name pos.first
      ^ "/" ^ actions_name pos.bets

let name pos =
  match pos.board with
  | None -> actions_name pos.bets
  | Some b ->
      Printf.sprintf "%s/%d:%s" (actions_name pos.first) b
        (actions_name pos.bets)

let rec fold f acc node =
  let acc = f acc node in
  match node with
  | Decision { children = xs; _ } | Chance { boards = xs; _ } ->
      Array.fold_left (fold f) acc xs
  | Folded _ | Showdown _ | Leaf _ -> acc
