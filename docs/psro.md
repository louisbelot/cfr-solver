# Populations of best responses

`Psro` is policy-space response oracles (Lanctot et al. 2017) for any number
of players. Each player keeps a population of strategies, starting from "first
action everywhere". The meta-game is the tensor of expected values between
every combination of members, a meta-solver picks a mixture over each
population, and every player adds a response to the others' mixtures. With a
Nash meta-solver and exact best responses this is the double oracle method
(McMahan, Gordon and Blum 2003); with uniform weights it is fictitious play
over the population.

Mixing strategies in an extensive-form game is not the same as averaging their
probabilities at each information set. `Psro.mixture` weights each strategy by
its own reach of the information set, so the result plays exactly like picking
one strategy at random at the start of the hand. A test checks that the value
of the mixture equals the weighted sum of values, to 1e-12, for random mixed
strategies in Leduc.

#### A warm-started meta LP

Double oracle adds one row and one column to the meta-game per iteration.
Solving the new LP from scratch made the meta-solver almost the whole cost:
0.05 ms per payoff entry and per best response, 1.2 s for one cold LP on a
random 160x160 game. `Meta_lp` keeps a simplex tableau alive across iterations.
It solves the column player's problem, max sum(y) subject to (A + c) y <= 1 and
y >= 0, with the shift c making every entry positive, so the game value is
1/z - c and the row player's mixture comes out of the dual prices of the slack
columns for free. That LP is cheap to grow in both directions:

- A new column is a new variable. The old basis stays primal feasible, its
  tableau column is B^-1 a, read off the slack columns that hold B^-1, and a
  few primal simplex pivots restore optimality.
- A new row is a new constraint. Its slack enters the basis and the old basis
  stays dual feasible, so the dual simplex repairs the one infeasible row.

The tableau is generic over the field, so the same code runs in exact
rationals and in floats. Floats needed real work. Double oracle matrices are
very degenerate, and past about 340 strategies the first version started
reporting optimal tableaus whose mixtures were 0.03 from an equilibrium of the
restricted game. Three changes fixed it. Entries that the tolerance calls zero
are still divided and eliminated (the first version skipped them and left
them stale). The ratio test is Harris's two-pass rule: relax every bound by
1e-9, then take the largest pivot within that step. And after every solve the
normalized mixtures are checked against the stored matrix; if the restricted
game's duality gap is above 1e-10, the tableau is rebuilt from the original
matrix with the same basis, the way revised simplex codes reinvert. On the
full Leduc run that rebuild happens twice.

```
$ cfr-solver psro -g leduc --iterations 403 --meta nash,uniform --svg docs/img/psro-leduc.svg
nash        403 iterations, populations 403/404, value -0.085606, NashConv 5.88e-11, 20.4s
uniform     403 iterations, populations 404/404, value -0.140735, NashConv 0.348, 5.1s
```

Fictitious play never stops on its own, so the run is capped at 403. Double
oracle stops there by itself, and it stops at the same place with a cap of 3000.

![NashConv of double oracle and fictitious play in Leduc](img/psro-leduc.svg)

The same 160 iterations that took 95.3 s with a cold LP per iteration now take
1.1 s, and double oracle runs to the end: after 403 iterations no best
response is new, the value is -0.085606424 (the exact sequence-form LP gives
-0.085606424) and NashConv is 6e-11.

#### Other meta-solvers and approximate oracles

`Meta_game` holds the meta-game tensor and two more solvers. Projected
replicator dynamics (PRD, from the PSRO paper) runs discrete replicator steps
on every population at once, projects each mixture back onto the simplex with
a floor of gamma/K per strategy, and returns the average over the trajectory
(10,000 steps of dt = 0.001, gamma = 1e-6). Alpha-rank (Omidshafiei et al.
2019) builds a Markov chain over pure profiles in which one population at a
time is invaded by a mutant, with fixation probability
(1 - e^(-alpha d)) / (1 - e^(-m alpha d)) for a payoff gain d, and uses the
marginals of its stationary distribution (alpha = 100, m = 50 here). The
fixation probability goes through `expm1` with a factored form for losses, so
alpha = 10^4 underflows to 0 instead of giving NaN. The stationary
distribution is a dense linear solve, which limits alpha-rank to a few
thousand profiles.

`Cfr_br` is an approximate oracle: k iterations of CFR+ for one player while
the others are frozen, returning the linearly weighted average. Its output is
mixed, so populations can hold mixed strategies, and the reach-weighted
mixing above handles that.

On Leduc after 50 iterations the alpha-rank and PRD mixtures are at NashConv
0.467 and 0.552, Nash at 1.18 and uniform at 2.12, so early on the softer
meta-solvers lead (docs/img/psro-meta-leduc.svg). Approximate responses help more
than a different meta-solver:

```
$ cfr-solver psro -g leduc --iterations 150 --meta nash --oracle best,cfr:10,cfr:100,cfr:1000
nash best        150 iterations, populations 150/151, value -0.076189, NashConv 0.129, 1.0s
nash cfr:10      150 iterations, populations 151/151, value -0.085071, NashConv 0.0882, 1.3s
nash cfr:100     150 iterations, populations 151/151, value -0.087379, NashConv 0.0519, 2.8s
nash cfr:1000    150 iterations, populations 151/151, value -0.085850, NashConv 0.0518, 16.9s
```

![NashConv by oracle in Leduc](img/psro-oracle-leduc.svg)

A pure best response adds one corner of the strategy space per iteration. A
CFR+ average after 100 iterations is already mixed wherever the opponent's
mixture leaves several actions close in value, so each new member covers more
of the equilibrium's support. Going from 100 to 1000 CFR+ iterations buys
nothing.

Three-player Kuhn has no LP meta-solver (the code refuses one for games that
are not two-player zero-sum), so it runs PRD, alpha-rank and uniform. PRD with
exact best responses stops after 10 iterations at NashConv 0.192: PRD's
mixture is not a Nash equilibrium of the meta-game, every best response to it
is already in the population, and nothing new gets added. With the CFR+ oracle
it keeps going, to 0.084 at 30 iterations. Alpha-rank reaches 0.214 (best) and
0.139 (CFR+) in 10 iterations, where its chain already has 1331 states.
Full-tree DCFR gets three-player Kuhn to 6e-10, so populations are not how to
solve a game this small; the comparison between meta-solvers is the point.

![NashConv of PSRO in three-player Kuhn](img/psro-kuhn3.svg)

---

[All write-ups](README.md) · Next: [How it works](how-it-works.md)
