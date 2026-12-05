include Game.S

val public : history -> string
val observation : Game.player -> history -> string
val equilibrium : float -> Strategy.t
