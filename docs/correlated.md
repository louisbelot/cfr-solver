# Correlated equilibrium

A Nash equilibrium has every player randomize on their own. An extensive-form
correlated equilibrium (EFCE, von Stengel and Forges 2008) adds a mediator who
draws a joint pure strategy profile and whispers each move to its player only
when that player reaches the decision. Nobody is forced to obey; the profile is
an equilibrium if no player gains from a trigger deviation: follow the
recommendations until move `a` is recommended at infoset `I`, then ignore the
mediator and play some fixed continuation `y` from `I` on.

`Correlated` measures this for a uniform mixture of product profiles (the
empirical play of a learning run). For player i with sequence-form plan x_t,
gradient l_t (payoffs times everyone else's reach) and a trigger
sigma = (I, a), the gain of a continuation y is

```
(1/T) sum_t [ x_t[sigma] <l_t restricted to I's subtree, y>
              - <l_t restricted to sequences at or below sigma, x_t> ]
```

Both terms are linear, so one aggregated gradient per trigger is enough and the
best `y` is a backward-induction pass over the subtree. A brute force test
enumerates every pure strategy of two-player Kuhn and every pure continuation
of every trigger and agrees with it to 1e-12.

`Efce` is the trigger-regret dynamics of Farina, Celli, Marchesi and Gatti
(2021). Each trigger owns a regret minimizer over the strategies of its
subtree, fed with x_t[sigma] l_t, and regret matching over triggers mixes them
into a linear map phi(x) = sum_sigma lambda_sigma phi_sigma(x). The strategy
played is a fixed point x = phi(x), and the fixed point is what turns their
regret bound into a bound on the EFCE gap. It can be computed top-down: at an
infoset J with parent sequence p, the normalized action weights r solve

```
r_b (L + lambda_b) = c_b + sum_b' lambda_b' Y[b', b] r_b'
```

where L is the trigger weight on the path to p, c collects the triggers above
J that pass through it (weighted by x[sigma] and their continuation), and Y
holds the root behavior of the triggers at J itself. Adding a lazy diagonal
makes this the stationary distribution of a small Markov chain, which
`Markov.stationary` finds exactly by picking a closed recurrent class and
solving it. A test checks phi(x) = x against the definition of phi_sigma
(follow outside sigma's subtree, replace with x[sigma] y inside) for random
weights and continuations on Kuhn and three-player Kuhn.

On a 2x2 game EFCE is ordinary correlated equilibrium, which gives an
independent check: after 20,000 iterations on chicken the mixture's swap
gains, computed from the joint action distribution, equal the trigger gap to
1e-9 and are below 0.01.

```
cfr-solver efce -g kuhn3 -n 100000
cfr-solver efce -g sheriff --items 3 --rounds 1 -n 100000
```

EFCE gap of the empirical play at 100,000 iterations (`trigger+` uses RM+ for
the triggers and the local minimizers):

| game | trigger | trigger+ | cfr | cfr+ |
|------|--------:|---------:|----:|-----:|
| Kuhn, 2 players | 5.29e-04 | 4.87e-04 | 3.59e-04 | 2.51e-05 |
| Kuhn, 3 players | 1.58e-04 | 7.53e-05 | 1.91e-04 | 3.77e-06 |
| Sheriff, 3 items, 1 round | 1.24e-02 | 4.21e-03 | 1.01e-02 | 3.72e-04 |

![EFCE gap on Sheriff](img/efce-sheriff.svg)

The trigger dynamics fall at least as fast as the 1/sqrt(T) the theory promises. CFR+ does better
on all three games, and the reason is visible in the values: its iterates
settle on a Nash equilibrium, and a Nash equilibrium is an EFCE. Nothing
guarantees that (CFR only controls external regret, which gives coarse
correlated equilibria), but on these small games it happens. Vanilla CFR's
gap is not monotone on Sheriff: 9.9e-02 at 1,778 iterations, 1.96e-01 at
5,623, 3.3e-02 at 10,000.

## The mediator's best equilibrium

Every learning run on Sheriff ends at welfare around 0.8 (smuggler 0.78 to
0.79, sheriff 0.0003 to 0.04). The equilibria a mediator could pick are much
better. For two players and no chance, von Stengel and Forges show the EFCE
set is a polytope over a correlation plan xi(sigma1, sigma2), defined for
pairs of sequences whose infosets lie on a common path, with consistency
constraints like the sequence form's and one incentive block per trigger. The
block bounds the deviation value with the dual of the deviator's best
response LP, so each trigger adds a variable per infoset of its subtree.
`Efce_lp` builds that LP; the objective is welfare or one player's payoff.

Sheriff (Farina, Ling, Fang and Sandholm 2019): the smuggler loads 0 to n
illegal items, then in each of r rounds offers a bribe of 0 to 2 and the
sheriff answers pass or inspect; only the last round counts. Not inspecting
pays the smuggler 5n minus the bribe and the sheriff the bribe; inspecting
finds the items (fine 1 per item) or pays the smuggler 1 for a false alarm.
The rules follow OpenSpiel's `sheriff`.

```
cfr-solver efce-welfare --items 1,2,3,5,10 --rounds 1
```

| items | rounds | pairs | rows | SW-max EFCE | Farina et al. |
|------:|-------:|------:|-----:|-------------|---------------|
| 1 | 1 | 63 | 109 | (3.4444, 1.5556) | (3.00, 2.00) |
| 2 | 1 | 91 | 161 | (8.0000, 2.0000) | (8.00, 2.00) |
| 3 | 1 | 119 | 221 | (3.8861, 1.4304) | (3.89, 1.43) |
| 5 | 1 | 175 | 365 | (2.2825, 1.2601) | (2.28, 1.26) |
| 10 | 1 | 315 | 865 | (1.7616, 0.9319) | (1.76, 0.93) |
| 1 | 2 | 711 | 1135 | (3.0000, 2.0000) exact | (3.00, 2.00) |
| 2 | 2 | 1045 | 1637 | (8.0000, 2.0000) exact | (8.00, 2.00) |
| 3 | 2 | 1379 | 2183 | (8.0000, 2.0000) exact | - |
| 5 | 2 | 2047 | 3407 | (8.0000, 2.0000) exact | (8.00, 2.00) |

The welfare matches every published entry. At one item the optimum is not
unique: on the one-round game both solvers land on a 3.44/1.56 split of the
same total 5 (the exact one starts from the float basis and certifies it), and
on the two-round game the exact solver ends on the paper's 3/2. With three
items the best EFCE is worth 5.32 against the 0.8 the dynamics reach. The
second round only matters as a signal, and with it the mediator gets the full
10 from two items on.

The float tableau solves one round up to ten items in 0.18 s. With `--exact`,
ten items in one round take 0.15 s (4.54 s when the exact solver started from
the dense float tableau, 121.6 s on the first exact path). Two rounds used to
be where the dense float tableau stopped scaling: one item took 21.1 s, most of
it in exact pivots after the float pass ran out of pivots, and two items didn't
finish in four minutes. The sparse float pass hands over a basis that passes
the exact check with no exact pivots at all: one item in 0.69 s, two in 2.74 s,
three in 8.4 s and five in 129 s. At five items the float pass needs 33,409
pivots, which is why it gets 8(m+n) of them before it gives up and lets the
exact simplex carry on.

## Battleship

Sheriff is one of the two benchmarks Farina, Ling, Fang and Sandholm
(NeurIPS 2019) introduced for EFCE; the other is a general-sum Battleship,
and `Battleship` implements it with OpenSpiel's rules. Each player has an
H x W grid and the same fleet. The players take turns placing one ship at a
time (player 1 first), horizontally or vertically, without overlap and only
where the remaining ships still fit. Then they alternate shots at the other
grid, player 1 first, `shots` each, never twice at the same cell. The shooter
learns water, hit or sunk, the target sees where the shot landed, and the
game ends when a fleet is gone or the shots run out. A player scores the
value of the opponent's ships it sank minus gamma times the value of its own
losses, so with gamma = 2 every sinking costs welfare and the mediator's job
is to keep both fleets afloat.

The trees match OpenSpiel's published sizes (the table in
`battleship.h`, all six rows up to 2x3 with three shots, sequences,
infosets and terminals for both players), and the relevant-pair counts match
Table 2 of Farina et al.: 35,241 for the 2x2 board with three shots and
3,893,341 ("3.89M") for 2x3.

```
cfr-solver battleship --boards 3x1:2 --eps 1e-6 --lp
cfr-solver battleship --boards 2x2:3 --eps 1e-5
```

**Uniform play is a Nash equilibrium.** With one ship of length 1 every cell
is equally likely to hold the enemy ship, so no shot beats another and no
placement is safer. The uniform plan has a largest trigger gain of 0 on 3x1,
1.7e-17 on 2x2 and 8.9e-15 on 2x3. On the paper's worked example (3x1 board,
one ship, two shots) its welfare is -8/9, the paper's best Nash welfare, and
both fleets survive with probability 1/9.

**The paper's example, exactly.** The exact LP gives a SW-max EFCE of
(-1/9, -11/18), welfare -13/18, which is the value in the paper. With a
single ship, welfare is minus the probability that someone sinks, so the
mediator raises the chance of peace from 1/9 to 5/18 (their 2.5 times).
Player 1 still gets -1/9 and all of the gain goes to player 2, who moves
second and loses more in the uniform equilibrium. Learning with eps = 1e-6
gives -0.722221 in 3.7 s, and the bisection certifies that no EFCE is
above -0.722219.

**eps matters more here than on Sheriff.** The returned plan is an eps-EFCE,
and on Battleship a small slack in absolute terms buys a lot of welfare:
most triggers sit deep in the tree where their sequences are rarely
recommended, so their gains are tiny numbers and an eps of 1e-3 switches
them off. Every bisection step that ends with the upper certificate below 0
proves that no exact EFCE reaches that threshold, so each run also gives an
upper bound on the true optimum. On the 2x2 board with three shots
(predictive regret matching+, this machine):

| eps | learned welfare | max gain | exact optimum at most | games | iterations | seconds |
|----:|----------------:|---------:|----------------------:|------:|-----------:|--------:|
| 1e-3 | -0.453873 | 9.9e-04 | -0.453125 | 10 | 1,190 | 1.6 |
| 1e-4 | -0.685767 | 6.5e-05 | -0.685608 | 14 | 27,770 | 45.2 |
| 1e-5 | -0.702807 | 4.1e-06 | -0.702789 | 17 | 161,050 | 266.5 |
| 1e-6 | -0.703514 | 1.0e-06 | -0.703491 | 20 | 515,160 | 826.9 |

Uniform play is worth -0.9375 here (peace with probability 1/16), and the
best EFCE keeps both fleets afloat about 30% of the time. Plain regret
matching+ at eps = 1e-4 stops at -0.675303: also a valid 1e-4-EFCE, but its
certificates only rule out thresholds above -0.675232, and the predictive
run shows the exact optimum is below -0.685608. At eps = 1e-6 three of the
twenty steps hit the 100,000-iteration cap and counted as infeasible.

The effect grows with the board. On 2x3 with three shots, eps = 1e-4 returns
a plan with welfare -0.002137 and largest gain 9.0e-05 (3,380 iterations,
838 s), nearly peace, while the certificates only show that the exact
optimum is below -0.039856. Uniform play is worth -0.75 there. Closing that
gap would take an eps near 1e-6, which on the 2x2 board already needed half a
million iterations. Zhang et al. put the exact optimum at -0.375 (see
below). Even with warm starts, the first step at eps = 1e-5 (threshold -0.5,
feasible) had not finished after two hours: below the optimum the game value
is exactly 0, so every feasible step has to converge all the way to eps.

**Speed.** The 2x3 board has 3.9M relevant pairs and 62,328 triggers, and
the solver as first written spent 620 ms per iteration there, most of it
allocating: closures and boxed floats in every regret update, a fresh
deviation vector for each trigger, a copy of the gradient for each
backward pass. Flattening the trigger data into plain arrays, reusing one
buffer per pass and writing the hot loops as `for` loops (no `Float.max`,
which returns a boxed float) leaves the arithmetic in exactly the same order,
and the certificates after a fixed number of iterations are bit-for-bit the
same as before:

| game | pairs | before | after | words allocated per iteration |
|------|------:|-------:|------:|------------------------------:|
| Sheriff, 10 items, 2 rounds | 3,717 | 0.48 ms | 0.14 ms | 244,082 to 16,841 |
| Battleship 2x2, 3 shots | 35,241 | 3.54 ms | 1.08 ms | 1,688,416 to 124,705 |
| Battleship 2x3, 3 shots | 3,893,341 | 620 ms | 229 ms | 109,033,644 to 10,040,449 |

**Warm starts.** The bisection used to build a fresh solver for every
threshold. Both certificates stay valid however the iterates were produced:
the lower one evaluates the averaged plan itself, and the upper one is the
best response to the deviators' averaged mix, which bounds the game value by
weak duality. So `bisect` now keeps one solver for the whole search, and at
each new threshold it keeps the regrets of the mediator and of every deviator
and only clears the averages (`--cold` restores the old behaviour). The
regrets from the previous threshold are a good start because consecutive
thresholds differ by a halving step. Same eps (1e-5), back to back:

| board | cold iterations | cold seconds | warm iterations | warm seconds |
|-------|----------------:|-------------:|----------------:|-------------:|
| 3x1, 2 shots | 26,110 | 1.3 | 7,980 | 0.4 |
| 2x2, 2 shots | 38,930 | 19.1 | 4,850 | 2.2 |
| 2x2, 3 shots | 161,050 | 280.6 | 32,420 | 56.6 |

The brackets come out at least as tight: on 2x2 with three shots the warm run
returns -0.703377 and certifies -0.703369, against -0.702807 and -0.702789
cold. At eps = 1e-6 the warm run on that board takes 230,540 iterations and
408 s (cold: 515,160 and 827 s) and lands at -0.703517 with the bound
-0.703515. Going to 1e-7 does not work: steps start hitting the iteration cap
and the result gets worse, so 1e-6 is the floor in double precision here.

**Against the published optima.** Zhang, Farina, Celli and Sandholm
(*Optimal correlated equilibria in general-sum extensive-form games*, 2022)
solve Battleship exactly with their correlation DAG LP and list the optimal
welfare in their Table 2 (one ship of length 1, game 2Bhwr is an h x w board
with r shots each). Their 2B323 row has 191,916 terminals and 3,893,341
relevant pairs, the same counts as the 2x3 board above. At eps = 1e-5:

| game | concept | published | learned | certified bound | seconds |
|------|---------|----------:|--------:|----------------:|--------:|
| 2B222 | EFCE | -0.525 | -0.524425 | -0.524414 | 2.1 |
| 2B222 | EFCCE | -0.525 | -0.524053 | -0.524040 | 3.6 |
| 2B222 | NFCCE | 0.000 | 0.000000 | | 0.0 |
| 2B322 | EFCE | -0.317 | -0.316420 | -0.316406 | 237.6 |

"Learned" is the welfare of a plan whose largest trigger gain is at most 1e-5,
so it can sit slightly above the exact optimum; "certified bound" comes from
infeasibility certificates and is a hard upper bound on any exact
equilibrium. Every bound is consistent with the published value (rounded to
three decimals), and at eps = 1e-6 the 2B222 EFCE comes to -0.524965 with the
bound -0.524963 in 3.0 s. The NFCCE row is 0 because a coarse equilibrium can
commit both players to shooting where the other ship is not, before anyone
sees a recommendation. The exact LP route was far behind on these games
when this was written; the correlation DAG below now solves 2B222 exactly.

**Relative slack, measured.** Each trigger's deviation gain is in joint
probability units, so a trigger whose sequence is recommended with
probability 1e-3 can hide a conditional gain of 0.1 behind an absolute slack
of 1e-4, and with 504 triggers on 2B222 those slacks add up. `Optimal.reach`
gives each trigger's recommendation probability and `conditional` the worst
gain divided by it, which the command prints next to the absolute one. I
also tried putting the slack inside the game, as eps times the trigger's
reach on the obey side, so that the constraint becomes conditional. It was
slower for the same accuracy on 2B222 (191 s for the bracket
[-0.524353, -0.524170] against 20 s for [-0.524598, -0.524590] with plain
eps = 1e-5, both cold): the margin of a rarely recommended trigger is eps
times a tiny reach, and certifying it needs the duality gap to go below that.
The relaxed game was dropped and only the diagnostic kept.

## The correlation DAG

The correlation-plan LP above is exact only for triangle-free games, which
rules out private chance (Kuhn, Leduc) and anything with three players.
Zhang, Farina, Celli and Sandholm (2022) give an LP that is exact for every
timeable game, and `Corr_dag` implements it.

**The augmented game.** Make the mediator a player. At every node where a
player would act, the mediator moves first, at an information set that is
the original one (so the mediator has imperfect recall: it does not remember
its own earlier recommendations). For EFCE the acting player then sees the
recommendation and either follows it or plays something else; if it
deviates, the history records the trigger (infoset, recommended action) and
from then on that player acts for itself while the mediator keeps
recommending to the others. For EFCCE the player decides to deviate before
seeing the recommendation, and for NFCCE all deviations happen in a
pre-play round. Chance and terminal nodes copy over, with a dummy layer so
that every original layer becomes two and the augmented game stays timeable.
A mediator strategy is a correlated profile, and it is an equilibrium of the
chosen kind exactly when obeying is a best response for every player.

**The mediator's polytope.** Each player has perfect recall in the
augmented game, so its best response against a fixed mediator is a small
sequence-form LP, and its dual is linear in the mediator's strategy: one
free value per player infoset, one row per action, and a root row saying
that the best deviation is worth no more than obeying. The hard part is the
mediator's own strategy set, the sequence form of an imperfect-recall
player. The team belief DAG of Zhang, Farina and Sandholm (2022) represents
it with flows. Its decision nodes are beliefs: sets of same-level nodes that
the mediator can never tell apart later, found as connected components of a
graph where two nodes are joined when some mediator infoset lies below both.
At a belief the mediator picks one action for every infoset it touches (a
prescription); the children of the chosen nodes are split into components
again. The reach of a terminal is the flow into its leaf. The whole thing is
one LP: flow conservation, the dual rows for every player, and welfare (or
one player's payoff) as the objective.

**Building it.** Two augmented nodes are connected if they share a mediator
infoset below them, and below (h, tau) those are the original infosets under
h not owned by the deviating player. So each node keeps the sorted list of
mediator infosets in its subtree, and a union-find over an observation joins
nodes that share an entry. Beliefs are interned by their sorted node arrays.
The information complexity k of the paper (most distinct last infosets in a
public state) comes from the same machinery run with every player's
infosets.

```
cfr-solver dag 2B222
cfr-solver dag 3K3 --player 0
cfr-solver dag sheriff:3:1 --exact
```

**Checks.**

| game | concept | reference | DAG LP | seconds |
|------|---------|----------:|-------:|--------:|
| Battleship 3x1, 2 shots | EFCE | -13/18 (paper's example) | -0.722222 | 0.7 |
| Battleship 3x1, 2 shots | EFCCE | correlation-plan LP: -0.722222 | -0.722222 | 0.3 |
| Sheriff, 3 items, 1 round | EFCE / EFCCE / NFCCE | 420/79, 95/12, 540/53 | 5.316456, 7.916667, 10.188679 | 0.0 |
| 2B222 | NFCCE | 0.000 (Table 2) | 0.000000 | 0.3 |
| 2B222 | EFCCE | -0.525 (Table 2) | -0.525000 | 14.0 |
| 2B222 | EFCE | -0.525 (Table 2) | -0.525000 | 171.8 |
| Kuhn, 2 players | all three, player 1's payoff | -1/18 | -0.055556 | 0.0 |

- On triangle-free games the DAG LP and the correlation-plan LP agree
  exactly for all three concepts (Battleship 3x1, Sheriff with three items
  and one round, and one item with two rounds), including the paper's -13/18
  example and Sheriff's 420/79, 95/12 and 540/53.
- With private chance and three players there is no older LP to compare
  with, so the tests build one from the definitions: a three-player
  signalling game (chance tells player 1 a bit, player 2 sees player 1's
  signal, player 3 sees nothing), every pure profile as a variable and one
  constraint per trigger and pure continuation. The DAG optimum equals it for
  each concept and for welfare and each player's payoff, twelve LPs in all.
- On two-player Kuhn every concept gives player 1 exactly -1/18, the game
  value, as it must in a zero-sum game.
- k is 12 on three-player Kuhn with four ranks, as in the paper's Table 4.
  On 2B222 I get 7 where Table 2 has 8, and I have not found which counting
  convention differs.
- The DAG sizes do not match the paper's |E^c| column (3K4 EFCE: 32,733
  edges here, 249,508 there; 2B222 EFCE: 24,552 against 20,547), so the
  checks above rest on the optima, not on sizes.

**Where it stops.** The LP for 2B322 EFCE has 204,453 rows and 337,134
columns, and Gurobi solves the paper's version in 5 s. The float revised
simplex here is far from that, so the DAG currently checks and replaces the
learned brackets only on the small boards.

**A faster simplex for it.** The first 2B222 solves spent their time in the
float revised simplex, so that got three changes:

- The sparse LU kept its active submatrix in hash tables. It now uses flat
  row and column arrays with count lists for Markowitz pivoting, and looks
  at row singletons before searching columns. The factors and the eta file
  are stored as parallel int and float arrays instead of arrays of tuples,
  which ocamlopt boxes.
- With the factorization cheaper, the eta file is allowed to grow to ten
  times the factor size instead of three, so the basis is refactored about a
  third as often.
- `Lp.revised_float` and `Lp.maximize` take an optional crash basis. Without
  one, phase 1 starts from all artificials and spends most of its pivots
  pushing the root's unit of flow down the DAG one degenerate pivot at a
  time. `Corr_dag` passes the basis of a pure mediator strategy (the first
  prescription everywhere, one flow variable per conservation row) with
  every deviator's best-response values bottom-up, so only the players'
  root rows can be infeasible. `Lp` checks that the crash basis factors and
  is primal feasible and otherwise falls back.

Back to back on this machine, the commit before these changes against
after them (same driver, float solve unless marked exact):

| LP | before | after |
|----|-------:|------:|
| correlation plan, Battleship 3x1, float | 5.04 s | 1.68 s |
| correlation plan, Battleship 3x1, exact | 5.81 s | 1.75 s |
| correlation plan, Sheriff 3 items 2 rounds | 10.16 s | 2.22 s |
| correlation plan, 2B222 | not done in 25 min | 449 s |

And the DAG LP for 2B222 EFCCE (3,460 rows, 5,901 columns), measured along
the way with the same driver: 119.5 s with the old LU (96.7 s of it in
refactorization), 50.5 s with the array LU, 30.3 s with unboxed storage and
the larger eta budget, 15.1 s with the crash basis (17,121 pivots down to
9,902, most of the saved ones degenerate phase-1 pivots). The EFCE row of
2B222 now takes 172 s through the DAG, against 449 s for the
correlation-plan LP of the same game.

## Coarse correlation and sampled play

EFCE is the strongest of three nested notions. In an EFCE a player sees each
recommendation before deciding to deviate. In an extensive-form coarse
correlated equilibrium (EFCCE, Farina, Bianchi and Sandholm 2020) the player
must decide on reaching an infoset, before seeing the action recommended
there. In a normal-form coarse correlated equilibrium (NFCCE) the only allowed
deviation is to ignore the mediator from the start. Every EFCE is an EFCCE and
every EFCCE is an NFCCE.

The EFCCE gap reuses the EFCE machinery with one trigger per infoset instead of
per sequence. The deviator's weight is the probability that the recommended
plan reaches the infoset (the parent sequence's realization weight) and the
deviation is the best continuation over the same subtree. The NFCCE gain of a
player is the sum of the EFCCE gains at that player's root infosets, so a
single product profile gives back the usual best-response gain.

The empirical frequency of CFR's iterates has NFCCE gap at most the largest
player's average external regret, so it goes to zero in any game. Nothing
bounds its EFCE gap. `Coarse` is CFR written over the treeplex (regret matching
on counterfactual values from the sequence-form gradient), with two ways of
recording play: the exact mixture of the product profiles (like CFR-Jr), or
one sampled pure plan per player per iteration, with regrets updated against
the opponents' sampled plans (CFR-S, Celli, Marchesi, Bianchi and Gatti 2019).
The trigger dynamics take the same sampling option, which is the setting of
ICFR (Celli et al. 2020). `average` is the product of CFR's average
strategies, the classic output, which is not a coarse correlated equilibrium
in general-sum games.

```
cfr-solver cce -g shapley -n 100000 -r cfr-s,trigger-s --concept efce
cfr-solver cce -g sheriff --items 3 --rounds 2 -n 100000 --concept efcce
cfr-solver cce -g leduc3 -n 1000
```

Shapley's game shows the gap between the notions cleanly. Started from the
uniform Nash point, expected CFR never moves, but sampled play does. After
100,000 iterations CFR-S has a coarse gap of 1.4e-4 and a correlated
equilibrium gap of 0.093 that has hovered near 0.1 since iteration 100: regret
matching against sampled opponents cycles around the game, and the cycle is a
coarse equilibrium that both players would leave once they see their
recommendation. The sampled trigger dynamics get the CE gap down to 1.0e-3.

![EFCE gap of sampled play on Shapley's game](img/cce-shapley.svg)

Gaps at the end of each run (one seed for the sampled runs):

| game | run | EFCE | EFCCE | NFCCE |
|------|-----|-----:|------:|------:|
| Sheriff 3/2, 1e5 it. | cfr | 9.55e-03 | 9.65e-03 | 9.65e-03 |
| | cfr-s | 7.56e-02 | 3.90e-02 | 5.33e-03 |
| | average | 1.29e-02 | 1.35e-02 | 1.35e-02 |
| | trigger | 6.61e-03 | 4.91e-03 | 4.91e-03 |
| | trigger-s | 5.38e-02 | 4.61e-02 | 4.61e-02 |
| Leduc, 3 players, 1e3 it. | cfr | 8.79e-03 | 1.16e-02 | 3.38e-02 |
| | cfr-s | 2.17e-02 | 2.24e-02 | 9.78e-02 |
| | average | 1.14e-02 | 1.75e-02 | 4.91e-02 |
| | trigger | 4.89e-03 | 6.99e-03 | 2.48e-02 |
| | trigger-s | 3.58e-02 | 4.45e-02 | 1.99e-01 |

On two-round Sheriff CFR-S has the second smallest NFCCE gap (5.3e-3, behind
the trigger dynamics) and the largest EFCE gap (7.6e-2). The sampled trigger
dynamics beat CFR-S there only on the EFCE gap they are built for, and on
Leduc after 1,000 iterations they trail it on all three. Sampling adds
O(1/sqrt T) noise on top of the regret bound, and these are single seeds. On
Leduc the NFCCE gap is the largest of the three because it sums over each
player's root infosets (one per private card).

![EFCCE gap on two-round Sheriff](img/cce-sheriff.svg)

---

[All write-ups](README.md) · Next: [Steering learners](steering.md)
