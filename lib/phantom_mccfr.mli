type sampling = Outcome of { epsilon : float } | External

val sampling_name : sampling -> string

type t

val create :
  ?seed:int ->
  ?abstraction:Phantom.abstraction ->
  Phantom.board ->
  sampling ->
  t

val iterate : t -> unit
val run : t -> int -> unit
val iterations : t -> int
val touched : t -> int
val infosets : t -> int
val average : t -> Phantom.policy
