type root =
  | Ranges of float array * float array
  | Gadget of {
      player : Game.player;
      range : float array;
      alternatives : float array;
    }

type leaf =
  Leduc_tree.position -> float array -> float array -> float array * float array

type evaluator = float array -> float array -> float array * float array
type solver = Leduc_tree.position -> float array -> float array -> evaluator

type snapshot = {
  r0 : float array;
  r1 : float array;
  v0 : float array;
  v1 : float array;
}

type view = Average | Best of Game.player
type query = Current | Mean | Solved
type t

val create :
  ?leaf:leaf -> ?solver:solver -> ?query:query -> Leduc_tree.t -> root -> t

val iterate : t -> unit
val run : t -> int -> unit
val iterations : t -> int
val leaf_calls : t -> int
val tree : t -> Leduc_tree.t
val values : t -> view -> snapshot array
val iterates : t -> snapshot array
val dot : float array -> float array -> float
val value : t -> view -> Game.player -> float
val exploitability : t -> float
val strategy : t -> int -> float array

val add_rows :
  Leduc.deck ->
  Leduc_tree.position ->
  Leduc_tree.action array ->
  float array ->
  Strategy.t ->
  Strategy.t

val to_strategy : t -> Strategy.t
val exact : iterations:int -> Leduc.deck -> leaf
val warm : ?keep:bool -> iterations:int -> Leduc.deck -> unit -> leaf
val evaluate : t -> evaluator
val solver : iterations:int -> Leduc.deck -> solver
val on_policy : ?floor:float -> iterations:int -> Leduc.deck -> leaf
val recycled : growth:float -> solver -> unit -> solver
val warm_solver : iterations:int -> Leduc.deck -> unit -> solver
