type sampling = External | Outcome of { epsilon : float }

val outcome : sampling

type baseline = Rate of float | Mean | Predictive

val check_baseline : string -> baseline option -> unit
val baseline_rate : baseline option -> float
val sampling_name : sampling -> string

module Make (G : Game.S) : sig
  type t

  val create :
    ?seed:int ->
    ?weighting:Cfr.algorithm ->
    ?interval:int ->
    ?baseline:baseline ->
    ?eager:bool ->
    sampling ->
    t

  val traverse : t -> Game.player -> unit
  val iterate : t -> unit
  val run : t -> int -> unit
  val split : ?shared:bool -> t -> t
  val copy : ?shared:bool -> t -> t
  val iterations : t -> int
  val touched : t -> int
  val table : t -> Table.t
  val baselines : t -> float array
  val average_strategy : t -> Strategy.t
  val current_strategy : t -> Strategy.t
  val regrets : t -> (string * float array) list
  val strategy_sums : t -> (string * float array) list
end
