type example = {
  position : Leduc_tree.position;
  q0 : float array;
  q1 : float array;
  u : float array;
}

type t

val matrix :
  Leduc.deck -> Leduc_tree.position -> Lookahead.evaluator -> float array

val evaluator :
  Leduc.deck -> Leduc_tree.position -> float array -> Lookahead.evaluator

val solve : iterations:int -> Leduc.deck -> Value_net.situation -> example

val label :
  ?domains:int ->
  iterations:int ->
  Leduc.deck ->
  Value_net.situation array ->
  example array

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

val payoffs :
  t -> Leduc_tree.position -> float array -> float array -> float array

val solver : t -> Lookahead.solver
val leaf : t -> Lookahead.leaf
val error : t -> example array -> float
