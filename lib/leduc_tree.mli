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

val start : position
val id : node -> int
val action_name : action -> string
val stake : position -> float
val build : ?limit:bool -> Leduc.deck -> position -> t
val deal : Leduc.deck -> float array
val pairs : Leduc.deck -> int option -> float array array
val strength : int -> int -> int
val wins : Leduc.deck -> int -> float array array
val key : Leduc.deck -> position -> int -> string
val name : position -> string
val fold : ('a -> node -> 'a) -> 'a -> node -> 'a
