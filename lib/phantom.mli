type board = private {
  name : string;
  cells : int;
  lines : int array;
  won : bool array;
  size : int array;
}

val make : string -> int -> int array -> board
val grid : rows:int -> cols:int -> k:int -> board
val standard : board

type state

val root : state
val mover : state -> int
val legal : board -> state -> int
val key : state -> int
val cells : int -> int list

type step = Next of state | Over of float

val play : board -> state -> int -> step
val describe : board -> int -> string
val game : board -> (module Game.S)

type sizes = {
  histories : int;
  terminals : int;
  infosets : int array;
  pairs : int array;
}

val histories : board -> int * int
val infosets : board -> int -> int * int
val sizes : board -> sizes

type policy = int -> int -> float array

val of_strategy : board -> Strategy.t -> policy
val playout : board -> Rng.t -> policy array -> float
val best_response : ?domains:int -> board -> policy -> int -> float
val nash_conv : ?domains:int -> board -> policy -> float
val exploitability : ?domains:int -> board -> policy -> float
