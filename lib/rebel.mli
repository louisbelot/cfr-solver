val record :
  ?every:int ->
  (unit -> Lookahead.leaf) ->
  (unit -> Lookahead.leaf) * (unit -> Value_net.situation array)

val situations :
  ?every:int ->
  ?query:Lookahead.query ->
  Leduc.deck ->
  iterations:int ->
  (unit -> Lookahead.leaf) ->
  Value_net.situation array
