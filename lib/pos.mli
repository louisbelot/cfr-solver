module type GAME = sig
  include Game.S

  val public : history -> string
end

module Make (G : GAME) : sig
  type t

  val create :
    ?seed:int ->
    ?weighting:Cfr.algorithm ->
    ?interval:int ->
    ?epsilon:float ->
    ?baseline:Mccfr.baseline ->
    unit ->
    t

  val traverse : t -> unit
  val iterate : t -> unit
  val sweep : t -> unit
  val run : t -> int -> unit
  val split : t -> t
  val iterations : t -> int
  val touched : t -> int
  val table : t -> Table.t
  val estimate : t -> float
  val states : t -> int
  val histories : t -> int
  val covered : t -> int
  val baselines : t -> float array
  val average_strategy : t -> Strategy.t
  val current_strategy : t -> Strategy.t
  val regrets : t -> (string * float array) list
  val strategy_sums : t -> (string * float array) list
end
