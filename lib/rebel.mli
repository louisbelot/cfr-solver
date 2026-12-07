type 'a query = Leduc_tree.position -> float array -> float array -> 'a

val record :
  ?every:int ->
  (unit -> 'a query) ->
  (unit -> 'a query) * (unit -> Value_net.situation array)

val situations :
  ?every:int ->
  ?query:Lookahead.query ->
  Leduc.deck ->
  iterations:int ->
  (unit -> Lookahead.leaf) ->
  Value_net.situation array

val solved_situations :
  ?every:int ->
  Leduc.deck ->
  iterations:int ->
  leaf:(unit -> Lookahead.leaf) ->
  (unit -> Lookahead.solver) ->
  Value_net.situation array
