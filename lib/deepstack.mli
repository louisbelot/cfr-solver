type values = Average | Best | Iterates

val values_name : values -> string

type result = { strategy : Strategy.t; resolves : int; leaf_calls : int }

val play :
  ?values:values ->
  ?leaf:(unit -> Lookahead.leaf) ->
  ?solver:(unit -> Lookahead.solver) ->
  ?query:Lookahead.query ->
  Leduc.deck ->
  iterations:int ->
  Game.player ->
  result

val both :
  ?values:values ->
  ?leaf:(unit -> Lookahead.leaf) ->
  ?solver:(unit -> Lookahead.solver) ->
  ?query:Lookahead.query ->
  Leduc.deck ->
  iterations:int ->
  result

val exploitability : Leduc.deck -> Strategy.t -> float
