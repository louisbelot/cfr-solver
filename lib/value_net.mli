type example = {
  position : Leduc_tree.position;
  r0 : float array;
  r1 : float array;
  v0 : float array;
  v1 : float array;
}

type t

val range : Rng.t -> Leduc.deck -> int -> float array
val sample : iterations:int -> Leduc.deck -> Rng.t -> example

val generate :
  ?domains:int ->
  seed:int ->
  iterations:int ->
  Leduc.deck ->
  int ->
  example array

val train :
  ?hidden:int list ->
  ?steps:int ->
  ?batch:int ->
  ?lr:float ->
  seed:int ->
  Leduc.deck ->
  example array ->
  t

val predict :
  t ->
  Leduc_tree.position ->
  float array ->
  float array ->
  float array * float array

val leaf : t -> Lookahead.leaf
val error : t -> example array -> float
