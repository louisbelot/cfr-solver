type t
type result = { values : float array; vars : int; rows : int }

val build : ?concept:Efce_lp.concept -> Multi_tree.t -> t
val augmented : t -> int
val beliefs : t -> int
val edges : t -> int
val prescriptions : t -> int
val complexity : Multi_tree.t -> int
val size : ?objective:Efce_lp.objective -> t -> int * int * int
val solve : ?exact:bool -> ?objective:Efce_lp.objective -> t -> result option

val program :
  ?objective:Efce_lp.objective ->
  t ->
  int * (int * Rat.t) list * Lp.row list * int array
