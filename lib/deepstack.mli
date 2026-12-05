type values = Average | Best | Iterates

val values_name : values -> string

type result = { strategy : Strategy.t; resolves : int; leaf_calls : int }

val play :
  ?values:values ->
  ?leaf:Lookahead.leaf ->
  Leduc.deck ->
  iterations:int ->
  Game.player ->
  result

val both :
  ?values:values ->
  ?leaf:Lookahead.leaf ->
  Leduc.deck ->
  iterations:int ->
  result

val exploitability : Leduc.deck -> Strategy.t -> float
