module type GAME = sig
  include Pos.GAME

  val observation : Game.player -> history -> string
end

type solver =
  | Full of Cfr.algorithm
  | Sampled of { sampling : Mccfr.sampling; baseline : Mccfr.baseline option }
  | Public of { baseline : Mccfr.baseline option; epsilon : float }

type gadget = Safe | Unsafe
type values = Average | Best | Mixed of float

val gadget_name : gadget -> string
val values_name : values -> string
val solver_name : solver -> string

type solution = { sigma : Strategy.t; touched : int; table : Table.t option }

val solve :
  ?weighting:Cfr.algorithm ->
  ?warm:Table.t ->
  seed:int ->
  solver ->
  int ->
  (module Pos.GAME) ->
  solution

module Make (G : GAME) : sig
  type entry = { h : G.history; reach : float; own : float }

  type state = {
    public : string option;
    frontier : entry array;
    alternatives : (string * float) list;
  }

  type result = {
    strategy : Strategy.t;
    blueprint : Strategy.t;
    resolves : int;
    touched : int;
  }

  val initial : state
  val gadget : gadget -> Game.player -> state -> (module Pos.GAME)
  val best : Game.player -> Strategy.t -> entry array -> float array

  val successors :
    ?values:values -> Game.player -> Strategy.t -> state -> state list

  val play :
    ?gadget:gadget ->
    ?values:values ->
    ?keep:bool ->
    ?weighting:Cfr.algorithm ->
    ?seed:int ->
    ?preplay:int ->
    solver ->
    iterations:int ->
    Game.player ->
    result
end
