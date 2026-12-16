type quoting = Value | Book

type abstraction = {
  name : string;
  cuts : float array;
  band : float;
  quoting : quoting;
  scoop : bool;
}

val coarse : abstraction
val fine : abstraction
val book : abstraction
val scoop : abstraction
val full : abstraction
val abstractions : abstraction list

type spot = { key : string; labels : string array; moves : Figgie.action array }

val spot :
  ?abs:abstraction ->
  dealt:int array ->
  seen:int array ->
  hand:int array ->
  others:int array ->
  bids:Figgie.quote option array ->
  offers:Figgie.quote option array ->
  me:int ->
  phase:int ->
  unit ->
  spot

val restrict : spot -> spot

val seen_cards :
  players:int -> seat:int -> int array -> Figgie.trade list -> int array

type pace = Clock | Events

type rules = {
  players : int;
  rounds : int;
  pace : pace;
  abstraction : abstraction;
}

type state =
  | Deal
  | Between of { g : Figgie.t; dealt : int array array; round : int }
  | Turn of {
      g : Figgie.t;
      dealt : int array array;
      round : int;
      order : int array;
      pos : int;
    }
  | Quiet of Figgie.t

type step =
  | Over of float array
  | Draw of (Rng.t -> state)
  | Move of { seat : int; g : Figgie.t; dealt : int array array; round : int }

val check : rules -> unit
val final : rules -> int
val closing : rules -> int -> bool
val step : rules -> state -> step
val advance : rules -> state -> Figgie.action -> state
val sizes : Figgie.t -> int array

val situation :
  rules ->
  seat:int ->
  dealt:int array ->
  hand:int array ->
  trades:Figgie.trade list ->
  sizes:int array ->
  bids:Figgie.quote option array ->
  offers:Figgie.quote option array ->
  round:int ->
  spot

val spot_at : rules -> seat:int -> Figgie.t -> int array array -> int -> spot

module type CONFIG = sig
  val rules : rules
end

module Make (_ : CONFIG) : Lazy_mccfr.GAME with type state = state

module type FIELD = sig
  include CONFIG

  val field : Figgie.bot array
end

module Against (_ : FIELD) : Lazy_mccfr.GAME with type state = state

val bot :
  ?abs:abstraction ->
  name:string ->
  pace:pace ->
  rounds:int ->
  Lazy_mccfr.policy ->
  Figgie.bot
