type averaging = Simple | Weighted | Clipped of float | Full

val averaging_name : averaging -> string

module Make (G : Multi.S) : sig
  type t

  val create :
    ?seed:int ->
    ?weighting:Cfr.algorithm ->
    ?interval:int ->
    ?averaging:averaging ->
    ?baseline:Mccfr.baseline ->
    ?pooled:bool ->
    unit ->
    t

  val split : t -> t
  val traverse : t -> int -> unit
  val iterate : t -> unit
  val run : t -> int -> unit
  val accumulate : t -> int -> Strategy.t -> unit
  val iterations : t -> int
  val touched : t -> int
  val infosets : t -> int
  val tree : t -> Multi_tree.t
  val average_strategy : t -> Strategy.t
  val current_strategy : t -> Strategy.t
  val regrets : t -> (string * float array) list
  val strategy_sums : t -> (string * float array) list
end
