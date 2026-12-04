type sampling = Outcome of { epsilon : float } | External

val sampling_name : sampling -> string

type discount = { every : int; alpha : float; beta : float; gamma : float }

val linear : int -> discount
val dcfr : int -> discount

type baseline =
  | Infoset of float
  | History of { rate : float; bits : int }
  | Predictive of { bits : int }

val baseline_name : baseline -> string

type t

val create :
  ?seed:int ->
  ?abstraction:Phantom.abstraction ->
  ?baseline:baseline ->
  ?floor:float ->
  ?linear_average:bool ->
  ?discount:discount ->
  ?eager:bool ->
  Phantom.board ->
  sampling ->
  t

val iterate : t -> unit
val run : t -> int -> unit
val estimate : ?baseline:bool -> t -> int -> float

type table = { lookups : int; misses : int; evictions : int }

val table : t -> table
val iterations : t -> int
val touched : t -> int
val infosets : t -> int
val average : t -> Phantom.policy
val current : t -> Phantom.policy
