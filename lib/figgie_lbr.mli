type continuation = Passive | Profile

type config = {
  samples : int;
  proposals : int;
  retries : int;
  grid : int array;
  continuation : continuation;
}

val default : config

type observation = {
  seat : int;
  before : int;
  sizes : int array;
  bids : Figgie.quote option array;
  offers : Figgie.quote option array;
  round : int;
  move : Figgie.action;
}

type stats = {
  mutable decisions : int;
  mutable passes : int;
  mutable quotes : int;
  mutable takes : int;
  mutable blind : int;
}

val candidates :
  int array -> Figgie.t -> int -> close:bool -> Figgie.action array

val propose :
  Rng.t ->
  players:int ->
  me:int ->
  int array ->
  float array ->
  Figgie.deck * int array array

val likelihood :
  Figgie_abs.rules ->
  Lazy_mccfr.policy ->
  int array array ->
  offers:Figgie.quote option array ->
  Figgie.trade list ->
  observation list ->
  (float * int array array) option

val play :
  ?stats:stats ->
  config ->
  Figgie_abs.rules ->
  Lazy_mccfr.policy ->
  Rng.t ->
  float

val selfplay : Figgie_abs.rules -> Lazy_mccfr.policy -> Rng.t -> float

type result = { lbr : float array; base : float array; stats : stats }

val evaluate :
  ?domains:int ->
  config ->
  Figgie_abs.rules ->
  Lazy_mccfr.policy ->
  games:int ->
  seed:int ->
  result
