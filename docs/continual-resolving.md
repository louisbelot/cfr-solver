# Continual resolving

Everything above solves the whole game offline. Continual resolving
(Moravcik et al. 2017, DeepStack) plays online instead: solve once, then
every time it is our turn, throw away the stored strategy for the rest of the
game and solve again from the current public state. Sustr, Kovarik and Lisy
(2019) wrote it for any two-player zero-sum game and ran it with MCCFR as the
solver (MCCR). `Continual.Make` is that loop for any game that exports
`public` and `observation : player -> history -> string` (a player's private
view; Kuhn and Leduc have both).

The state carried from one decision to the next is two vectors over the
histories of the public state S where we act: our range (chance times the
probability of our own past actions, as actually played) and one number per
opponent infoset, the value it could get by steering the game to S. The
re-solve runs on a gadget game: chance picks a history of S in proportion to
our range, the opponent first chooses between taking that value (`t`) and
playing on (`f`), and below `f` the real game continues to the end. Because
the opponent can always take its old value, the re-solved strategy cannot
give it more than the last solve did (Burch, Johanson and Bowling 2014), so
errors add up across decisions instead of compounding. The gadget is itself
a `Pos.GAME`, so CFR+, outcome sampling, VR-MCCFR and every POS variant run
on it unchanged.

To score a continual resolver you need the whole strategy it would play,
which depends on the public path. The resolver's output depends only on the
public state, so `play` walks every public path, re-solves once at every
public state where the player acts (Leduc: 48 per seat after the first solve)
and glues the answers together; the exploitability below is that of both
seats together, against an exact best response.

```
$ dune exec cfr-solver -- continual -g leduc --solvers cfr+ --gadget safe,unsafe --values best,average --cfr-iterations 10,30,100,300,1000,3000,10000
```

![CFR+ resolving on Leduc with three kinds of opponent values](img/continual-values.svg)

| CFR+ iterations per solve | 100 | 1,000 | 3,000 | 10,000 |
|---|---:|---:|---:|---:|
| first solve alone | 0.0134 | 0.000252 | 0.0000367 | 0.0000054 |
| resolving, best-response values | 0.0246 | 0.000555 | 0.000165 | 0.0000452 |
| resolving, average-profile values | 0.0441 | 0.0434 | 0.0430 | 0.0432 |
| unsafe (no gadget) | 0.600 | 0.754 | 0.724 | 0.706 |

Unsafe resolving re-solves with both players' ranges and no `t` option. It
is a disaster on Leduc and gets worse as the solves get better, which is the
point of the gadget. On Kuhn it ends at 0.175 against 0.00008.

The middle row was the first version and it plateaus at 0.043. The opponent
values there were the counterfactual values of the last solve's average
profile, which is what MCCR averages from its samples. The theorem wants the
opponent's best-response values. At an infoset the opponent reaches, the two
agree near equilibrium. At one it never reaches, nothing forces its average
strategy to be any good, so its value is too low, and the re-solve happily
"exploits" an opponent who would never be there, while the real opponent
simply goes there. The check (`--values mixed:0.001`): keep the average
values but switch to the best-response value only where the opponent's own
reach is below 1e-3. That is 78 of the 288 values on Leduc, and
exploitability drops from 0.043 to 0.00045 (with a threshold of 1e-6, 13
values switch and it is still 0.036). Five-rank Leduc shows the same plateau (0.028 average vs 0.00033
best response at 1,000 iterations). `Continual.best` computes the values
with one best-response pass over the subgame, weighting each history by our
range; at the root it equals `Best_response.value` to 1e-9 (tested).

## Sampled re-solving

MCCR re-solves with outcome sampling, and Davis, Schmid and Bowling (2020)
argued that baselines make sampled re-solving competitive. With `keep` each
re-solve also starts from the previous solver's regrets and average sums,
matched by infoset key (Sustr et al.'s "keep" variant; `Table.transfer`).
Leduc, CFR+ weighting, 4 seeds, 10^5 iterations per solve:

```
$ dune exec cfr-solver -- continual -g leduc --seeds 4 --keep false,true --iterations 100,316,1000,3162,10000,31623,100000 --csv docs/data/continual-leduc.csv
```

| solver | first solve | resolving | resolving, keep |
|---|---:|---:|---:|
| outcome sampling | 0.334 | 0.327 | 0.235 |
| VR-MCCFR (outcome) | 0.0660 | 0.0722 | 0.0600 |
| POS, no baseline | 0.259 | 0.196 | 0.134 |
| POS, learned baselines | 0.00704 | 0.0141 | 0.0152 |
| POS, predictive baselines | 0.00738 | 0.0164 | 0.0144 |

The chart has the keep runs and the CFR+ re-solves, by nodes touched per
solve:

```
$ dune exec cfr-solver -- continual -g leduc --seeds 4 --solvers cfr+,vr-os,pos,pos-learned,pos-predictive --keep true --iterations 100,316,1000,3162,10000,31623,100000 --cfr-iterations 10,30,100,300,1000,3000 --svg docs/img/continual-leduc.svg
```

![Sampled continual resolving on Leduc](img/continual-leduc.svg)

With baselines, POS re-solving is 5x better than VR outcome sampling at the
same iteration count and 20x better than plain outcome sampling, but each POS
iteration touches 3.4x more nodes, and per node the two tie: POS with learned
baselines at 31,623 iterations (7.6x10^5 nodes per solve) reaches 0.075, VR
outcome sampling at 10^5 (7.1x10^5 nodes) 0.072. The chart is drawn by nodes
for that reason. Without baselines POS is no better than outcome sampling.
Re-solving helps when the first solve is poor (every solver at 10^3
iterations: 0.78 to 1.12, against 1.7 to 2.2 for the first solve alone) and
costs about a factor of two once the first solve is good, since a path
crosses up to five sampled solves (the first one and four re-solves) and each
adds its own error. Keep helps
early and on the noisy solvers, and is a wash or slightly worse at the end
for the baseline ones (learned 0.0141 vs 0.0152), the same pattern Sustr et
al. report. Predictive and learned baselines tie here; with only 10^5
iterations spread over gadgets of a few hundred public states, the
zero-variance regime of the predictive baseline doesn't arrive in time.

## Depth-limited re-solving

DeepStack does not re-solve to the end of the game. Each re-solve stops at the
end of the current betting round and asks a value function what the rest is
worth, given both players' ranges at that point. `Continual` can't do that:
its gadget is a game over histories, and a leaf there needs one number per
history, while the value of a public state depends on how both players got
there. So this part has its own representation, a public tree over range
vectors, the way DeepStack's lookahead is built.

`Leduc_tree` builds the public tree of Leduc with any number of ranks: one
node per public state, the private card left as a vector over ranks. Dealing
by rank makes the hands correlated (both players can't hold the last suit of
a rank), so chance enters as a weight matrix per pair of hands,
`W[c0][c1] = P(c0, c1) / (P(c0) P(c1))`, times `P(board | c0, c1)` after the
flop. With ranges that include each player's own deal probability, the
counterfactual value of a hand is `v0(c0) = sum over c1 of W[c0][c1] r1(c1)
u(c0, c1)`, a matrix-vector product at every terminal. `build ~limit:true`
cuts round 1 at the board and puts a `Leaf` where round 2 would start.

`Lookahead` runs CFR+ (alternating updates, linear averaging) over that tree
with a vector of regrets per public node. The root is either a pair of
ranges or the safe re-solving gadget: per opponent hand, regret matching
between taking its alternative value and playing on, with our range fixed.
At a leaf it calls the value function with the current ranges, every pass,
as CFR-D does (Burch, Johanson and Bowling 2014). Two value functions:

- `Lookahead.exact`: solve the round-2 subgame from those ranges with 200
  CFR+ iterations, and return each player's best-response values against the
  other's average. Equilibrium values at a fixed pair of ranges are not
  unique per hand, and for a hand the opponent almost never holds, the
  solver's average strategy is nearly uniform and its value is far too low.
  The first version returned those, and the re-solves built on them were as
  bad as unsafe resolving (0.57 on Leduc). Best-response values brought it to
  0.035.
- `Value_net`: DeepStack's counterfactual value network, scaled down. The
  input is both normalized ranges, the board and the stake; the output is one
  value per hand and player, in units of the stake and conditional on the
  hand (so the opponent's range mass and card removal come back out exactly
  when it is used). The last layer is DeepStack's zero-sum correction,
  `Autodiff.zero_sum`: it subtracts the range-weighted error from every
  output so the two players' values always sum to zero. Training data are
  random situations: board and stake uniform, each range drawn by DeepStack's
  recursive split over hands sorted by strength on the board, targets from
  `exact`. Loss is Huber (`Autodiff.huber`), Adam, batch 128.

`Deepstack.play` is the continual resolving loop on top: solve from the root,
then at every public state where the player acts, or where a new round starts,
re-solve with the gadget, our range from the last solve and the opponent's
values at that node. Which opponent values to hand over turned out to matter
more than anything else:

- `Best`: best response to our average strategy in the last solve (what
  `Continual` uses). Below a depth limit this is wrong in a new way: our
  average trunk with the subgames re-solved at the average ranges is not the
  strategy CFR-D converged to, and its best-response values are too low.
- `Iterates`: the opponent's counterfactual values averaged over iterations
  with the same linear weights as the average strategy, which is what
  DeepStack passes on. CFR-D's guarantee is for the trunk average combined with
  the per-iteration subgame solutions, and these are exactly the opponent's
  values against that combination. They are also right for off-path hands,
  because counterfactual regret doesn't depend on the opponent's own reach.

Full depth, CFR+ iterations per solve (Leduc, both seats, exact best
response):

```
$ dune exec cfr-solver -- deepstack -g leduc --leaves full --values iterates,best,average --iterations 30,100,300,1000,3000,10000
```

| values | 30 | 100 | 300 | 1,000 | 3,000 | 10,000 |
|---|---:|---:|---:|---:|---:|---:|
| iterates | 0.0932 | 0.0145 | 0.00216 | 0.000492 | 0.000124 | 0.0000397 |
| best | 0.108 | 0.0190 | 0.00255 | 0.000560 | 0.000222 | 0.0000584 |
| average | 0.116 | 0.0366 | 0.0332 | 0.0409 | 0.0409 | 0.0409 |

Iterate values beat best-response values at every budget, by up to 1.8x, and
the average-profile values plateau at 0.041 as they did in `Continual`. The
best-response row lands next to `Continual`'s CFR+ re-solves (0.000560 here,
0.000555 there at 1,000), which run on history gadgets with their own CFR+. Five-rank Leduc is the same picture (iterates 0.000244,
best 0.000323, average 0.0285 at 1,000).

Then the depth limit, with iterate values:

```
$ dune exec cfr-solver -- deepstack -g leduc --iterations 30,100,300,1000,3000 --csv docs/data/deepstack-leduc.csv --svg docs/img/deepstack-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc5 --iterations 30,100,300,1000,3000 --csv docs/data/deepstack-leduc5.csv --svg docs/img/deepstack-leduc5.svg
```

| game | leaves | 30 | 100 | 300 | 1,000 | 3,000 | seconds at 3,000 |
|---|---|---:|---:|---:|---:|---:|---:|
| leduc | full depth | 0.0932 | 0.0145 | 0.00216 | 0.000492 | 0.000124 | 3 |
| leduc | exact | 0.112 | 0.0310 | 0.0126 | 0.00672 | 0.00401 | 771 |
| leduc | net | 0.109 | 0.0608 | 0.0607 | 0.0642 | 0.0627 | 6.2 |
| leduc5 | full depth | 0.0956 | 0.0114 | 0.00193 | 0.000244 | 0.0000683 | 8 |
| leduc5 | exact | 0.0766 | 0.0134 | 0.00327 | 0.000918 | 0.000873 | 1,193 |
| leduc5 | net | 0.103 | 0.0579 | 0.0559 | 0.0567 | 0.0582 | 10.6 |

![Depth-limited continual resolving on Leduc](img/deepstack-leduc.svg)

![Depth-limited continual resolving on five-rank Leduc](img/deepstack-leduc5.svg)

On five-rank Leduc, exact leaves track full depth (0.00092 against 0.00024
at 1,000 iterations per solve) and then stop at 0.00087. That floor is the
200-iteration leaf solve: its own error is in every leaf value. On three-rank
Leduc they converge, but slowly: 0.0040 at 3,000 against 0.00012 at full
depth. The leaves are not the problem there. With 1,000 leaf iterations
instead of 200 the 300-iteration run was 0.0133 against 0.0126 (30 leaf
iterations: 0.036). The trunk is
what converges slowly, and the likely cause is the non-uniqueness above: with
three ranks the subgame equilibria have many ties, the solver's per-hand
answer jumps as the ranges move from one iteration to the next, and CFR-D's
trunk sees that as a noisy payoff. Full depth doesn't have the problem,
because there the subgame strategy is the CFR iterate itself, which moves
smoothly.

The network sets its own floor, and the floor follows its error. On Leduc a
64x64 net with held-out error 0.078 (mean absolute error per hand, in
stakes, weighted by range) stops at 0.10; 128x128x128 at 0.056 stops at
0.061. On five ranks the same two nets have errors 0.103 and 0.076 and stop around 0.078 and 0.057. A net call is about 120x cheaper than an exact leaf (6.2 s against
771 s for the 3,000-iteration Leduc run; the 106 s first measured here was a
slowdown from parked worker domains, explained below), but at this size the exact solve
is cheap anyway; the point of the net is that it stays the same size when
the subgame below it doesn't.

Tests: the public tree has exactly the history game's 288 Leduc infosets
(and five-rank's), chance weights sum to one, CFR+ on it reaches Leduc's
value -0.085606 to 1e-3, and its best response equals `Best_response` on the
history game to 1e-9 for Leduc and five-rank Leduc after 1, 7 and 60
iterations. Exact leaves match the full solve's subgame values at all 15
round-2 starts to 2e-4, the safe gadget holds the opponent to its old values,
the network output is zero-sum and homogeneous in the opponent's range mass,
training cuts held-out error by more than half, and iterate values beat
average values by more than 3x at 300 iterations. Autodiff's two new pieces
are gradient-checked against finite differences.

## Smoother leaves, and where the value net is trained

With exact leaves the three-rank trunk converges slowly (0.0067 at 1,000
iterations per solve, against 0.00049 at full depth). The guess above was that
the leaf answers jump from one outer iteration to the next. Two ways to make
them move smoothly:

- `Lookahead.warm`: one solver per leaf position, kept for the whole re-solve.
  Each call moves its root to the new ranges, runs a few more CFR+ iterations
  from the stored regrets and returns best-response values. Keeping the
  average strategy across calls as well (`~keep:true`) never converges on
  Leduc (0.14 to 0.17 at every budget): that average mixes strategies
  computed for old ranges, and the best response exploits the lag. The
  default keeps the regrets and restarts the average on every call.
- `~query:Mean`, the CFR-AVG of Brown et al. (2020, ReBeL, appendix I): ask the
  leaf about the average reach instead of the current one, then difference
  the answers back to the current iterate,
  `v_t = (W_t v(avg_t) - W_(t-1) v(avg_(t-1))) / w_t`, with the trunk's linear
  weights. The lookahead keeps the weighted reach sums per leaf and player,
  so the identity is exact when the leaf is linear in the opponent's reach.
  A test runs a showdown-shaped linear leaf both ways and gets the same solve
  to 1e-9. This is the differenced version the paper used in its
  experiments, not the one its Theorem 5 covers.

```
$ dune exec cfr-solver -- deepstack -g leduc --leaves full,exact,warm --query current,mean --warm 30 --iterations 30,100,300,1000 --csv docs/data/leaves-leduc.csv --svg docs/img/leaves-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves full,exact,warm --query current,mean --warm 30 --iterations 30,100,300,1000 --csv docs/data/leaves-leduc5.csv
```

| game | leaves | query | 30 | 100 | 300 | 1,000 | seconds at 1,000 |
|---|---|---|---:|---:|---:|---:|---:|
| leduc | full depth | | 0.0932 | 0.0145 | 0.00216 | 0.000492 | 0.9 |
| leduc | exact, 200 | current | 0.112 | 0.0310 | 0.0126 | 0.00672 | 235 |
| leduc | exact, 200 | mean | 0.0868 | 0.0629 | 0.0364 | 0.0204 | 221 |
| leduc | warm, 30 | current | 0.105 | 0.0571 | 0.0410 | 0.0303 | 35 |
| leduc | warm, 30 | mean | 0.0896 | 0.0642 | 0.0590 | 0.0566 | 33 |
| leduc5 | full depth | | 0.0956 | 0.0114 | 0.00193 | 0.000244 | 2.5 |
| leduc5 | exact, 200 | current | 0.0766 | 0.0134 | 0.00327 | 0.000918 | 472 |
| leduc5 | exact, 200 | mean | 0.0754 | 0.0269 | 0.0151 | 0.00911 | 317 |
| leduc5 | warm, 30 | current | 0.0689 | 0.0134 | 0.0100 | 0.00908 | 62 |
| leduc5 | warm, 30 | mean | 0.0679 | 0.0257 | 0.0350 | 0.0521 | 65 |

![Leaf variants on Leduc](img/leaves-leduc.svg)

Neither helps past the first few dozen iterations. CFR-AVG wins at 30 (0.087
against 0.112 on Leduc) and then falls behind: the difference multiplies
whatever error the leaf has by about t/2, and a 200-iteration solve has an
error per call that does not shrink as the trunk converges. Warm leaves are
7x cheaper per call, but they return values that are not as good. At fixed
ranges, 50 warm calls of 20 iterations leave the leaf solution 0.0107 away
from equilibrium (sum of the two best-response values), one fresh 20-iteration
solve 0.0187 and a 1,000-iteration solve 0.00015. So the warm regrets help
about 2x, and the short average is the limit. On five ranks warm leaves stop
near 0.009, where 30-iteration averages put their floor. These results rule
out the cheap fixes for the slow three-rank trunk; they do not explain it.

The second half is the value network. DeepStack trains on random situations:
ranges from recursive random splits over hands sorted by strength on the
board. The leaves of a depth-limited re-solve see something else, round-1
reach ranges, close to monotone in card rank and independent of the board.
ReBeL (Brown et al. 2020) trains on the belief states that search actually
reaches, with the values of the search rooted there as targets. With one
depth limit in Leduc the search below a leaf is the exact round-2 solve, so
those targets are the same labels `Lookahead.exact` gives.

`Rebel.record` wraps any leaf and keeps every k-th query (position and both
ranges, copied); `Rebel.situations` runs depth-limited continual resolving
from both seats with it; `Value_net.label` solves the queries in parallel.
The `rebel` command compares five ways to get training data, all with the
same 128x128x128 net, 20,000 Adam steps and 200-iteration labels:

- oracle: queries from resolving with exact leaves (300 iterations, every
  10th query). Cheating at scale, since it needs the exact solver.
- mixed: the 20,000 random situations plus the oracle queries.
- random: DeepStack's 20,000 random situations.
- dagger g: start from the random net, resolve with the current net, label
  its queries, add them to the data and retrain (Ross, Gordon and Bagnell
  2011). This is the version that only needs the net and a solver for the
  states below it.

```
$ dune exec cfr-solver -- rebel -g leduc --generations 3 --csv docs/data/rebel-leduc.csv --svg docs/img/rebel-leduc.svg
```

Errors are mean absolute error per hand in stakes on 2,000 held-out random
situations and on 114 held-out queries from a different resolving run
(exact leaves, 100 iterations, every 100th query); exploitability is
continual resolving from both seats with the net at the leaves:

| data | situations | error, random | error, play | 100 | 300 | 1,000 |
|---|---:|---:|---:|---:|---:|---:|
| oracle | 3,418 | 0.239 | 0.0158 | 0.0363 | 0.0225 | 0.0151 |
| mixed | 23,418 | 0.0541 | 0.0288 | 0.0378 | 0.0304 | 0.0355 |
| random | 20,000 | 0.0559 | 0.0528 | 0.0608 | 0.0607 | 0.0642 |
| dagger 1 | 23,416 | 0.0545 | 0.0368 | 0.0391 | 0.0314 | 0.0297 |
| dagger 2 | 26,833 | 0.0530 | 0.0321 | 0.0404 | 0.0317 | 0.0270 |
| dagger 3 | 30,250 | 0.0543 | 0.0280 | 0.0391 | 0.0288 | 0.0243 |

![Where the value net is trained](img/rebel-leduc.svg)

The random net is barely worse on random situations than on play (0.056
against 0.053), yet its 0.06 floor comes down by 2.6x once the data includes
what search asks: each DAgger round lowers both the play error and the
exploitability at 1,000 iterations (0.0297, 0.0270, 0.0243). The oracle net
is the best of all at 0.015, but it is fragile. It knows nothing outside the
queries (0.24 on random situations), and with every third query instead of
every tenth (11,394 situations, play error 0.012) resolving collapsed to
0.66: in the first iterations of a re-solve the ranges are nowhere near the
converged ones, the net answers nonsense there, and the trunk follows it.
The random situations are what keep the mixed and DAgger nets sane at those
early queries.

One systems bug fell out of this. The first runs of the data loop took 690 s
to collect queries that the same resolving run produces in 70 s. After
`Value_net.generate`, the shared `Pool` keeps 15 worker domains parked on a
condition variable, and in OCaml 5 every minor collection is a
stop-the-world across all domains: a parked domain answers through its
backup thread, which on Windows costs about 20 ms per collection (1,456
minor collections: 1.8 s with no workers, 31.6 s with 15 parked, measured by
`Gc.quick_stat`). With three parked workers the slowdown is only 1.3x, which
is why nobody saw it before. `Pool.release` joins the workers and leaves the
pool usable (the next `run` spawns them again, about 50 ms for 15 domains);
`Value_net.label` and `Deep_cfr.train` called it when their parallel part was
done, until the pool learned to retire idle workers by itself (below). The earlier timing of the net leaves above (106 s for a 3,000-iteration
run) was taken in the slowed process; with the release, net leaves at 1,000
iterations per solve take 1.5 s against 235 s for exact leaves.

Tests: kept warm leaves are bit-identical to one long solve (8 calls of 25
iterations against `exact` with 200), restarted warm leaves end closer to
equilibrium than a fresh solve of the same length, mean queries reproduce
current queries exactly on a linear leaf and differ on solved ones, the
recorder keeps exactly every k-th call with copied ranges and passes values
through untouched, recorded situations are round-2 starts, `label` agrees
with `sample`, and a released pool runs again with fresh workers.

## CFR-AVG as Theorem 5 states it

The differenced CFR-AVG above is the version ReBeL ran in its experiments.
Its Theorem 5 (Brown et al. 2020, appendix I) covers a different one: on
iteration t, each leaf is the root of a subgame solved exactly at the public
belief state that the average policy reaches, and the values passed back up
are the values of that solved subgame when the trunk plays its current
iterate. So the leaf has to deal with two pairs of ranges at once. It solves
at the average ones and is evaluated at the current ones. A value net that
maps ranges to values can't do that, which is why the paper switched to the
differenced update. An exact leaf can.

- `Lookahead.solver` returns an evaluator instead of values. It solves the
  round-2 subgame at the given ranges and hands back a function from ranges
  to the values of that fixed solution: one walk of the subgame with its
  average strategy. Tests check that the evaluator is linear in the
  opponent's reach, zero-sum at any pair of ranges, and within 1e-3 of the
  best-response values at the ranges it was solved at (1,000 iterations).
- `~query:Solved` keeps the same per-leaf weighted reach sums as `Mean`,
  solves at the average reach and evaluates at the current reach. On a
  linear leaf it gives exactly the CFR-D solve.
- `Lookahead.warm_solver` is the warm leaf with an evaluator. `Lookahead.on_policy`
  is the control: the same exact solve at the current ranges, returning the
  solution's own values instead of best responses (`--leaves policy`).

```
$ dune exec cfr-solver -- deepstack -g leduc --leaves exact,warm --query current,mean,solved --warm 30 --iterations 30,100,300,1000 --csv docs/data/solved-leduc.csv
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves exact,warm --query current,mean,solved --warm 30 --iterations 30,100,300,1000 --csv docs/data/solved-leduc5.csv
$ dune exec cfr-solver -- deepstack -g leduc --leaves full,exact,policy --query current,solved --iterations 30,100,300,1000 --csv docs/data/cfravg-leduc.csv --svg docs/img/cfravg-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves policy --iterations 30,100,300,1000 --csv docs/data/policy-leduc5.csv
```

| game | leaves | query | 30 | 100 | 300 | 1,000 |
|---|---|---|---:|---:|---:|---:|
| leduc | exact, 200 | current | 0.112 | 0.0310 | 0.0126 | 0.00672 |
| leduc | exact, 200 | mean | 0.0868 | 0.0629 | 0.0364 | 0.0204 |
| leduc | exact, 200 | solved | 0.0807 | 0.0180 | 0.00583 | 0.00185 |
| leduc | policy, 200 | current | 0.141 | 0.137 | 0.0870 | 0.0956 |
| leduc | warm, 30 | current | 0.105 | 0.0571 | 0.0410 | 0.0303 |
| leduc | warm, 30 | mean | 0.0896 | 0.0642 | 0.0590 | 0.0566 |
| leduc | warm, 30 | solved | 0.0671 | 0.0262 | 0.0218 | 0.0222 |
| leduc5 | exact, 200 | current | 0.0766 | 0.0134 | 0.00327 | 0.000918 |
| leduc5 | exact, 200 | mean | 0.0754 | 0.0269 | 0.0151 | 0.00911 |
| leduc5 | exact, 200 | solved | 0.0667 | 0.00840 | 0.00146 | 0.000627 |
| leduc5 | policy, 200 | current | 0.124 | 0.120 | 0.109 | 0.103 |
| leduc5 | warm, 30 | current | 0.0689 | 0.0134 | 0.0100 | 0.00908 |
| leduc5 | warm, 30 | mean | 0.0679 | 0.0257 | 0.0350 | 0.0521 |
| leduc5 | warm, 30 | solved | 0.0623 | 0.0113 | 0.00568 | 0.00494 |

![CFR-AVG as Theorem 5 states it, on Leduc](img/cfravg-leduc.svg)

The sound version wins at every budget on both decks. On three ranks it
reaches 0.00185 at 1,000 iterations per solve against 0.0067 for CFR-D, 3.6x
lower, with the same number of leaf solves (the evaluation is one extra walk
of a small subgame, and the two runs took 405 s and 387 s side by side). On
five ranks it is 0.00063 against 0.00092. It also helps warm leaves (0.022
against 0.030 on Leduc, 0.0049 against 0.0091 on five ranks), where the
differenced version made them worse. This is the opposite of ReBeL's figure
6, where the sound version lost to CFR-D on turn endgame hold'em with an
oracle net. One difference that may matter: the CFR-D leaves here return
best-response values against the subgame average, as DeepStack does, and
not the values of the equilibrium.

The policy control separates the two changes, and it is bad: 0.096 at 1,000
on Leduc and 0.103 on five ranks, barely moving after 100 iterations. So the
gain comes from where the leaf is solved, not from returning the solution's
own values. A likely reason: CFR+ keeps zeroing regrets, so the current
iterate often brings no weight at all of some hand to a leaf. The subgame
solve then plays that hand arbitrarily and its on-policy value says nothing
about what the hand is worth. The average reach almost never has such holes.
The floor experiment under "The policy leaf's holes" below confirms it.

ReBeL also points out that the average policy moves slowly, so a CFR-AVG leaf
could reuse old answers instead of solving on every iteration.
`Lookahead.recycled ~growth` tries that: a leaf is re-solved only when its
call count reaches the next term of a geometric schedule (every call while
the ratio adds less than one call, then call c, ceil(g c) and so on), and
between solves the last solution is evaluated at the current ranges.

```
$ dune exec cfr-solver -- deepstack -g leduc --leaves exact --query solved --recycle 1.1 --iterations 30,100,300,1000,3000
$ dune exec cfr-solver -- deepstack -g leduc --leaves exact --query solved --recycle 1.02 --iterations 100,300,1000
```

It doesn't work. With a ratio of 1.1 (about 70 solves per leaf in a
1,000-iteration re-solve instead of 2,000) Leduc stalls between 0.044 and
0.057 and five ranks near 0.010. With 1.02 (about 250 solves) it reaches
0.018 on Leduc and 0.0031 on five ranks at 300 iterations, then gets worse
at 1,000 (0.025 and 0.0054). The theorem needs the subgame solved at the
current average, and a subgame equilibrium can move a long way for a small
change in ranges, so a solution from a few iterations back can be far from
the one the trunk should be playing against. The runs are in
`docs/data/recycle-leduc.csv` and `docs/data/recycle-leduc5.csv`.

## Theorem 5 with a network

The sound CFR-AVG above needs a leaf that is solved at one pair of ranges and
evaluated at another, and a value net that maps ranges to values can't do
that. But the evaluator has a simple shape. Once the subgame strategy is
fixed, player 0's counterfactual value for card c0 is

    v0[c0] = stake * sum over c1 of  w(c0, c1) * U(c0, c1) * r1[c1]

where w is the card-removal weight of the pair on that board and U(c0, c1)
is the expected payoff of the fixed profile, in stakes, when those two cards
are dealt. Player 1's values use the same matrix: v1 = -stake (w * U)^T r0.
So a solved subgame is a payoff matrix, and evaluating it at new ranges is a
matrix-vector product. That is the bilinear form DeepStack writes down for
terminal nodes, applied to a whole subgame.

`Solution_net` learns that matrix. Its input is the same encoding the value
net uses (normalized ranges at which the subgame was solved, the board, the
pot), its output is the n x n matrix U, and the evaluator it returns is the
product above. The current ranges never go into the network: linearity
handles them exactly, and the result is zero-sum at any pair of ranges by
construction.

- `Solution_net.matrix` reads U off any evaluator by probing it with unit
  vectors (one walk per opponent card), and `Solution_net.evaluator` turns a
  matrix back into an evaluator. A test runs a full solved-query resolve and
  checks every one of its leaf answers against the probed matrix to 1e-9.
  The exploitability of the two runs is not identical (0.1212 against 0.1180
  at 20 iterations): the two answers differ by about 1e-15, and CFR+ floors a
  regret of -1e-16 at zero but keeps +1e-16, which is enough to change the
  played strategy.
- Labels come from exact 200-iteration solves of random DeepStack-style
  situations (`Solution_net.generate`, now built on `Pool.map`), and
  `--dagger N` adds rounds of retraining on the situations the solved search
  itself asks about (`Rebel.solved_situations`, every 10th query at 300
  iterations per solve).
- The loss is a Huber loss over the matrix entries, weighted by how often the
  pair is dealt at the situation's ranges, w(c0, c1) r0[c0] r1[c1]. The
  first version weighted every possible pair equally and was worse (table
  below). Entries for pairs that the ranges almost never reach are not
  pinned down by the game: any equilibrium of the subgame is a valid label,
  and equilibria can differ a lot off the path.

```
$ dune exec cfr-solver -- deepstack -g leduc --leaves exact,policy,net --query current,solved --floor 0.01 --iterations 30,100,300,1000 --csv docs/data/netsolved-leduc.csv --svg docs/img/netsolved-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc --leaves net --query solved --dagger 2 --iterations 30,100,300,1000 --csv docs/data/dagger-leduc.csv
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves net,policy --query solved,current --floor 0.01 --dagger 2 --iterations 30,100,300,1000 --csv docs/data/netsolved-leduc5.csv
```

Exploitability of the resolved strategy by CFR+ iterations per re-solve (20,000
training situations, 20,000 Adam steps, 128x128x128):

| game | leaves | query | 30 | 100 | 300 | 1,000 |
|---|---|---|---:|---:|---:|---:|
| leduc | exact | current | 0.112 | 0.0310 | 0.0126 | 0.00672 |
| leduc | exact | solved | 0.0807 | 0.0180 | 0.00583 | 0.00185 |
| leduc | value net | current | 0.109 | 0.0608 | 0.0607 | 0.0642 |
| leduc | solution net, equal weights | solved | 0.0885 | 0.0567 | 0.0655 | 0.0710 |
| leduc | solution net, equal weights, 2 DAgger rounds | solved | 0.0797 | 0.0441 | 0.0376 | 0.0427 |
| leduc | solution net | solved | 0.0846 | 0.0543 | 0.0529 | 0.0483 |
| leduc | solution net, 2 DAgger rounds | solved | 0.0689 | 0.0325 | 0.0324 | 0.0346 |
| leduc5 | exact | current | 0.0766 | 0.0134 | 0.00327 | 0.000918 |
| leduc5 | exact | solved | 0.0667 | 0.00840 | 0.00146 | 0.000627 |
| leduc5 | value net | current | 0.103 | 0.0579 | 0.0559 | 0.0567 |
| leduc5 | solution net, equal weights | solved | 0.0888 | 0.0635 | 0.0636 | 0.0629 |
| leduc5 | solution net, 2 DAgger rounds | solved | 0.0904 | 0.0515 | 0.0568 | 0.0586 |

![Solved leaves from a network, on Leduc](img/netsolved-leduc.svg)

The network version of Theorem 5 works and beats the value net under CFR-D on
three ranks at every budget, but it keeps a floor set by the network's error
and does not come near the exact solved leaves. On Leduc with random training
situations it reaches 0.048 at 1,000 iterations against 0.064 for the value
net; with two DAgger rounds 0.035. The value net with DAgger did better
on 2026-12-05 (0.030, 0.027 and 0.024 after one, two and three rounds), so the
sound update does not buy back what the harder target costs. On five ranks
the two nets are level (0.059 against 0.057 at 1,000) and DAgger changes
little. The matrix has n^2 entries against 2n values, and its range-weighted
error is larger: 0.077 stakes on held-out Leduc situations against 0.056 for
the value net, 0.13 against 0.076 on five ranks. A resolve at 1,000
iterations takes 9 s with the solution net against 413 s with exact solved
leaves (same machine, same load).

## The policy leaf's holes

The on-policy control (`--leaves policy`) solves the subgame at the current
ranges and returns that solution's own values, and on 2026-12-06 it stalled
near 0.1. The guess was that the CFR+ current iterate brings zero reach of
some hands to a leaf, the solve then plays those hands arbitrarily, and
their values are noise. `Lookahead.on_policy ~floor` tests it: the subgame is
solved at each range plus `floor` times its mean entry, so every hand gets a
little reach, and the solution is still evaluated at the real ranges. The
floor is relative to the range's own scale, so the leaf stays homogeneous in
each range (tested).

| game | leaves | 30 | 100 | 300 | 1,000 |
|---|---|---:|---:|---:|---:|
| leduc | policy | 0.141 | 0.137 | 0.0870 | 0.0956 |
| leduc | policy, floor 0.01 | 0.116 | 0.0299 | 0.0129 | 0.00656 |
| leduc | policy, floor 0.1 | 0.0898 | 0.0323 | 0.0216 | 0.0201 |
| leduc | exact (best response) | 0.112 | 0.0310 | 0.0126 | 0.00672 |
| leduc5 | policy | 0.124 | 0.120 | 0.109 | 0.103 |
| leduc5 | policy, floor 0.01 | 0.0582 | 0.00868 | 0.00249 | 0.00155 |
| leduc5 | exact (best response) | 0.0766 | 0.0134 | 0.00327 | 0.000918 |

A 1% floor fixes it completely. On Leduc the floored policy leaf lands on the
best-response leaf to within 4% at every budget (the two lines overlap in the
chart above). On five ranks it is better than best-response values up to 300
iterations and worse at 1,000. A 10% floor distorts the solve too much and
stalls at 0.020. So the zero-reach holes were the whole problem, and the
solution's own values are as good a leaf as best responses once every hand
is in the subgame.

Tests: the probed matrix reproduces an exact evaluator at random ranges and
answers every leaf query of a real solved resolve to 1e-9; the solution net
is zero-sum and bilinear (scaling one range scales the other player's values
and nothing else); pairs that can't be dealt get 0; a training situation in
which no pair can be dealt no longer turns the network into NaN (it did
before the guard); labels don't depend on the number of domains; training
halves the held-out error; solved-search situations are round-2 states with
mass on both sides; `Pool.map` keeps order for any domain count; the policy
floor at 0 is the plain policy leaf, the floored leaf is homogeneous in each
range, and a negative floor is refused.

## Pool workers that retire

`Pool.release` after every parallel phase fixed the parked-domain cost, but
every call site had to remember it. The pool now does it itself. A worker
that finishes a job spins on an atomic for `linger` seconds (10 ms by
default), polling safepoints the whole time, so a stop-the-world collection
never waits on it. If no job comes, it takes the lock, looks once more,
marks its slot dead and returns, and its domain ends. `run` respawns dead
slots under the same lock before it publishes the job, so a worker either
sees the new job or has already marked itself dead and gets replaced. The job,
its party count and a closed flag sit in one immutable record behind a
single atomic, so a slow worker can never pair a new job with an old party
count. The caller waits by spinning on an atomic count of unfinished
parties instead of a condition variable, which keeps it out of a blocking
section while the workers allocate.

`bench pool [linger] [domains]` measures three things: 2,000,000 small list
allocations on the main domain right after a parallel run (397 minor
collections), 2,000 back-to-back runs of a tiny job, and five rounds of a
parallel phase followed by a serial one. Old and new pool, run alternately
on a machine that other jobs already kept at about 98% CPU (16 logical
cores):

| domains | pool | serial loop after a run | back-to-back run | 5 x (parallel, serial) |
|---:|---|---:|---:|---:|
| 4 | old | 90 ms | 21.1 us | 142 ms |
| 4 | new | 92 ms | 1.5 us | 150 ms |
| 8 | old | 105 ms | 45.9 us | 295 ms |
| 8 | new | 138 ms | 25.8 us | 328 ms |
| 16 | old | 6,741 ms | 185 us | 15,866 ms |
| 16 | new | 194 ms | 2,349 us | 7,026 ms |

The same serial loop in a fresh process takes 85 to 200 ms on that machine.
Parked workers only hurt when the domains cover every logical core: at 4 and
8 the old pool's serial loop runs at fresh speed, at 16 each minor collection
costs about 17 ms. The new pool takes that away. Dispatch is 14x faster at 4
domains, but at 16 on the busy machine it is 13x slower: a spinning worker
that the OS has descheduled holds up the job until its next time slice, while
a parked one gets woken by the scheduler. Deep CFR on Leduc (3 iterations,
1,000 traversals, 500 steps per network) runs in the same time with the old
pool and its explicit releases as with the new one without them: 3.9 and 4.4 s
against 4.2 and 4.4 s on 4 domains, 3.7 and 3.8 s against 4.2 and 3.9 s on 8.
A 16-domain Deep CFR run with the old pool had not finished after 10 minutes
on the busy machine and was stopped, so that case is still unmeasured.

Tests: solved queries match CFR-D on a linear leaf and need a solver, the
evaluator is linear, zero-sum and close to best response at its own ranges,
solved queries converge on Leduc (more than 3x lower exploitability from 10 to
200 iterations, under 0.02), recycling with ratio 1 is identical to plain
solving and ratio 2 solves at calls 1, 2, 4, 8, ... per position; idle
workers retire and later runs respawn them, 300 runs with zero linger and
changing party counts each run every index once, and a negative or NaN
linger is refused.

---

[All write-ups](README.md) · Next: [Three players](three-players.md)
