type t

val create : ?linger:float -> unit -> t
val default : unit -> t
val run : t -> int -> (int -> unit) -> unit
val workers : t -> int
val release : t -> unit
val shutdown : t -> unit
val map : ?domains:int -> ('a -> 'b) -> 'a array -> 'b array
