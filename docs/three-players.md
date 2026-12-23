# Three players

Two-player zero-sum is where CFR has its guarantee: the average strategy goes
to a Nash equilibrium. With three players it doesn't, and a Nash equilibrium
is a weaker promise anyway (each player's best reply to the other two, with no
game value to speak of). `Multi.S` is the game signature for any number of
players: terminals carry a payoff vector and decisions name a player index.
`Multi_cfr`, `Multi_br` and `Multi.Eval` are the solver, best response and
evaluator over it, and `Multi.Of_game` lifts any two-player game into it.
`Kuhn_n.game n` and `Leduc_n.game n` follow OpenSpiel's n-player rules: n + 1
ranks (two suits for Leduc), an ante of 1 each, and for Leduc folded players
are skipped and a round closes once everyone left has called the last raise.

Progress is NashConv, the sum over players of what each gains by switching to
a best response while the others keep their strategies:

```
$ dune exec cfr-solver -- multi -g kuhn3 -n 100000
kuhn3: 3 players, 48 infosets

nash conv of the average strategy
 iteration        cfr       cfr+       lcfr       dcfr
       100  8.952e-02  2.955e-03  6.905e-03  6.135e-03
      1000  1.657e-02  3.203e-05  1.500e-04  2.315e-05
     10000  2.772e-03  7.850e-07  6.022e-06  3.813e-08
    100000  1.010e-03  1.453e-07  4.214e-07  6.129e-10

            ms/it  values                         gains
cfr         0.010  -0.029475 -0.020676 +0.050150  2.275e-04 3.730e-04 4.100e-04
cfr+        0.026  -0.026888 -0.020833 +0.047721  1.652e-08 1.276e-07 1.186e-09
lcfr        0.026  -0.026232 -0.020833 +0.047065  4.693e-09 4.108e-07 5.923e-09
dcfr        0.029  -0.026100 -0.020833 +0.046933  4.767e-12 4.231e-10 1.850e-10
```

(Only some checkpoints are shown.) Three-player Kuhn is a four-card
deck, T J Q K. Szafron, Gibson and Sturtevant (AAMAS 2013) worked out a family
of equilibria for it by hand, with a parameter beta in [0, 1] that the second
player uses to move value between the other two: the first player gets
-(1 + 2 beta)/48 per hand, the second always -1/48, the third (1 + beta)/24.
The solver lands in that family without being told about it. The second
player's value is -0.020833 (-1/48) under CFR+, LCFR and DCFR, the first and
third match the formulas at beta = 0.126 for DCFR, and the first player never
opens with a bet, which is a feature of the family. The second player's
indifference also shows up in the run: beta for CFR+ moves from 0.138 at 1,000
iterations to 0.136 at 10,000 and 0.145 at 100,000 while NashConv keeps
falling, because every point on that segment is an equilibrium and nothing
pins the average to one of them.

![NashConv against iterations in three-player Kuhn](img/kuhn3.svg)

Leduc is where it gets less tidy. Lu, Zhu and Zhao (2023, score-based
equilibrium learning) report CFR failing to bring NashConv down any further on
three-player Leduc. The sizes in their table (13,878 infosets) match a
six-card deck, J Q K in two suits, which is `leduc3-6` here. With three hole
cards and a board out of six cards there is a lot of card removal.

```
$ dune exec cfr-solver -- multi -g leduc3-6 -n 1000
leduc-3p-3r: 3 players, 4203 infosets
 iteration        cfr       cfr+       lcfr       dcfr
       100  1.303e+00  1.829e-01  5.192e-01  1.490e-01
       200  9.905e-01  5.712e-02  2.782e-01  3.968e-02
       500  6.154e-01  1.353e-02  1.368e-01  1.852e-02
      1000  5.040e-01  4.676e-03  1.547e-01  1.302e-02

            ms/it  values                         gains
cfr         1.578  -0.094658 +0.000463 +0.094196  1.555e-01 1.776e-01 1.709e-01
cfr+        4.221  -0.001474 -0.194565 +0.196039  1.297e-03 1.895e-03 1.484e-03
lcfr        4.157  -0.066414 -0.050438 +0.116853  5.341e-02 3.997e-02 6.128e-02
dcfr        4.061  -0.052683 -0.025511 +0.078194  5.447e-03 4.311e-03 3.262e-03
```

LCFR goes back up between 500 and 1,000 iterations and DCFR flattens out
after 500. The values
disagree too: CFR+ ends near an approximate equilibrium where the second
player loses 0.195 a hand and the first breaks even, DCFR near one where the
second player loses 0.026. Both have every player within 0.006 of a best
response, so these are different approximate equilibria, not one equilibrium
reached at different speeds. Here the algorithm picks the equilibrium.

![NashConv against iterations in six-card three-player Leduc](img/leduc3-6.svg)

With the eight-card deck (T J Q K in two suits, OpenSpiel's default for three
players) the picture is closer to the two-player one, with one exception:

```
$ dune exec cfr-solver -- multi -g leduc3 -n 10000
leduc-3p: 3 players, 7428 infosets
 iteration        cfr       cfr+       lcfr       dcfr
      1000  1.458e-01  6.948e-03  2.033e-02  3.702e-03
      2000  9.228e-02  3.546e-03  1.894e-02  1.734e-03
      5000  5.757e-02  1.786e-03  1.615e-02  5.844e-04
     10000  5.066e-02  1.652e-03  1.868e-02  2.975e-04

            ms/it  values                         gains
cfr         3.850  -0.083587 -0.009240 +0.092827  1.266e-02 1.648e-02 2.151e-02
cfr+       10.394  -0.094972 -0.008612 +0.103584  6.078e-04 6.065e-04 4.376e-04
lcfr       10.300  -0.084803 -0.008830 +0.093633  5.480e-03 6.246e-03 6.957e-03
dcfr       10.475  -0.094683 -0.008702 +0.103384  1.035e-04 1.078e-04 8.618e-05
```

DCFR keeps falling (3.0e-4 at 10,000 iterations) and CFR+ slows down, but
LCFR stops near 2e-2 from 1,000 iterations on and drifts back up. CFR+ and
DCFR agree on the values to about 3e-4 here, so in the bigger deck they head
for the same region of the strategy space.

![NashConv against iterations in eight-card three-player Leduc](img/leduc3.svg)

The game sizes are checked against the paper's table: with suits told apart
(OpenSpiel's convention) the six-card game has 13,878 infosets and 396,120
histories, and two-player Leduc 936 and 9,450. `Leduc_n` merges suits, which
gives 4,203 and 288 infosets, so the test converts back by counting two suited
versions of every first-round infoset, two of every second-round infoset that
pairs the board and four of the rest.

The n-player solver started as a direct recursion that returned a fresh
utility vector from every node. Moving to flat regret tables and per-depth
buffers, the way `Cfr` already works, took two-player Leduc from 0.204 to
0.055 ms an iteration (the two-player solver does 0.040) and eight-card
three-player Leduc from 40.2 to 12.2 ms, with identical output.

## External sampling with three or more players

`Multi_mccfr` is external-sampling MCCFR on `Multi.S`, the way Lanctot
describes it for n players: one pass per player, where the player traversing
tries every action at their own decisions and everything else (chance and all
the other players) is sampled once from the current strategy. The sampled
counterfactual value of a terminal is just its payoff, so the regret update is
the same as with two players. On a two-player game lifted with `Multi.Of_game`
it reproduces `Mccfr` bit for bit: same nodes touched, same regrets, same
average strategy, under vanilla weighting, DCFR every 10 iterations and linear
weighting, on Kuhn and Leduc.

The part that does not carry over is the average strategy. With two players,
external sampling adds the current strategy at every opponent node it passes.
A node of player p is reached with probability pi_c(h) pi_p(h) when the other
player is the one traversing, and pi_c summed over an infoset is the same
every iteration, so this is the reach-weighted average up to a constant per
infoset. With three players the traverser's pass also samples the third
player, and the visit probability picks up that player's reach as well. The
average then weights each iteration by how likely a third party was to let the
game get there, which has nothing to do with p. OpenSpiel's code says as much
about its default ("does not compute the estimate as described by the
(unbiased) stochastically-weighted averaging") and keeps it because it is
faster and seems to work better. There are three options here:

- `Simple`: add the current strategy at every non-traverser node (the
  two-player rule, biased with three players).
- `Weighted`: add it divided by the sampled reach of the players other than
  the traverser and the owner. In expectation that is pi_p(I) sigma(I) times
  the sum of pi_c over the infoset, the right weight.
- `Full`: an exact walk of the whole tree after every iteration, weighting by
  own reach, like OpenSpiel's `FULL`. Exact and no longer cheap.

The test that tells them apart freezes the regrets and alternates two fixed,
very different profiles A and B on three-player Kuhn, so the right answer is
the own-reach-weighted mix of A and B, computed exactly. The largest error over
all infosets, by number of rounds:

| rounds  | simple | clipped 2 | clipped 4 | clipped 16 | weighted |
|--------:|-------:|----------:|----------:|-----------:|---------:|
| 5,000   | 0.053  | 0.048     | 0.067     | 0.030      | 0.035    |
| 20,000  | 0.052  | 0.049     | 0.038     | 0.010      | 0.010    |
| 80,000  | 0.046  | 0.043     | 0.050     | 0.0070     | 0.0064   |
| 320,000 | 0.046  | 0.040     | 0.044     | 0.0047     | 0.0025   |

The weighted error falls like one over the square root of the samples; the
simple one settles at 0.046 and stays there. `Full` matches to 1e-12. The
clipped columns are `Clipped c`, which divides by the sampled reach but never
multiplies by more than c. At c = 1 it is `Simple` exactly and with no clip
it is `Weighted` exactly (both checked bit for bit). In between it keeps a
bias that does not go away: clipping at 2 or 4 barely improves on simple, and
at 16 it is close to weighted until 80,000 rounds and then stalls at about
twice its error. Clipping at 64 never binds in this test, since both profiles
put at least 0.05 on every action.

Then whole runs, at equal nodes touched (every node a traversal visits or a
full-tree pass walks), with full-tree vanilla CFR and DCFR for reference and
three seeds averaged for each sampled run. `es-linear` is simple averaging
with linear weighting applied every 1,000 iterations (discounting every table
entry every iteration would cost far more than the traversal).

```
$ dune exec cfr-solver -- multi-es -g leduc3 -b 3000000000 --seeds 3
leduc-3p: 3 players, mean of 3 seeds for the sampled runs

nash conv of the average strategy
 nodes touched          cfr         dcfr           es  es-weighted      es-full    es-linear
     1.000e+05    1.261e+01    1.261e+01    6.458e+00    6.537e+00    1.276e+01    6.423e+00
     1.000e+06    6.170e+00    9.884e+00    1.860e+00    1.914e+00    1.284e+01    1.573e+00
     1.000e+07    1.298e+00    1.073e+00    3.579e-01    3.782e-01    1.211e+01    2.696e-01
     1.000e+08    2.264e-01    2.173e-02    8.048e-02    8.595e-02    8.539e+00    7.058e-02
     1.000e+09    6.701e-02    2.771e-03    3.035e-02    3.454e-02    2.949e+00    3.212e-02
     3.000e+09    4.262e-02    7.009e-04    2.360e-02    2.693e-02    1.652e+00    2.766e-02

                  cpu s  values (first seed)
cfr               79.58  -0.083174 -0.009766 +0.092940
dcfr              72.48  -0.094634 -0.008780 +0.103415
es                94.47  -0.082719 -0.008722 +0.091442
es-weighted      101.31  -0.082693 -0.008815 +0.091509
es-full           32.13  -0.102767 -0.052449 +0.155216
es-linear         95.05  -0.082806 -0.009035 +0.091841
```

(Only some checkpoints are shown.) External sampling is ahead until about 2e7
nodes, and then DCFR passes it and keeps going: 7.0e-4 at 3e9 against 2.4e-2.
Against vanilla CFR, which is what external sampling estimates, it stays about
twice as good the whole way. The unbiased average loses to the biased one at
every checkpoint, by up to 22 percent near the end (on the six-card deck it
is 0 to 11 percent behind and finishes 2 percent ahead, inside the noise). Dividing by a reach that can be small
makes some updates very large, and that variance costs more than the bias,
which shrinks on its own as consecutive strategies get closer together. `Full`
is hopeless when measured this way: every iteration pays for the whole tree to
average a strategy that only moved along a few sampled paths. Linear weighting
helps early and ends slightly behind plain averaging.

If the unbiased average loses because of a few huge weights, clipping them
should win it back. It does not. Same budget, three seeds each:

```
$ cfr-solver multi-es -g leduc3 -r es,es-weighted,es-clip4,es-clip16 -b 3000000000 --seeds 3
 nodes touched           es  es-weighted     es-clip4    es-clip16
     1.000e+07    3.579e-01    3.782e-01    3.656e-01    3.734e-01
     1.000e+08    8.048e-02    8.595e-02    8.314e-02    8.477e-02
     1.000e+09    3.035e-02    3.454e-02    3.330e-02    3.395e-02
     3.000e+09    2.360e-02    2.693e-02    2.659e-02    2.679e-02
```

(Rows cut to four; each column was its own run.) Capping every weight at 4
closes about half the gap to simple averaging at 1e7 and 1e8 nodes, a third at
1e9 and a tenth at 3e9. Large weights explain the early part. What is left at
the end is the reweighting itself: `Simple` counts an iteration less when a
third player was unlikely to let the game reach the node, which the textbook
average does not do, and in this game that turns out to be the better average.
Four-player Leduc, one seed, says the same: at 3e9 nodes simple is at
2.472e-02, weighted 3.052e-02, clipped at 4 2.955e-02 and at 16 2.979e-02.

![NashConv against nodes touched in eight-card three-player Leduc](img/es-leduc3.svg)

The six-card deck is the game where vanilla CFR stalls (Lu, Zhu and Zhao), and
external sampling stalls with it:

```
$ dune exec cfr-solver -- multi-es -g leduc3-6 -b 3000000000 --seeds 3
 nodes touched          cfr         dcfr           es  es-weighted      es-full    es-linear
     1.000e+07    1.099e+00    3.332e-01    5.825e-01    6.404e-01    1.145e+01    5.170e-01
     1.000e+08    4.521e-01    1.649e-02    2.061e-01    2.192e-01    5.747e+00    2.372e-01
     1.000e+09    2.786e-01    1.098e-02    1.951e-01    1.962e-01    1.603e+00    2.286e-01
     3.000e+09    3.238e-01    9.216e-03    1.910e-01    1.879e-01    9.453e-01    2.025e-01
```

From 1e8 nodes on, every sampled variant except `Full` sits between 0.16 and
0.24 and full vanilla CFR wanders between 0.28 and 0.45. DCFR gets to 9.2e-3.
So the stall belongs to plain regret matching in this game, not to sampling,
and discounting is what gets past it.

![NashConv against nodes touched in six-card three-player Leduc](img/es-leduc3-6.svg)

Four players is where sampling pays for itself. `leduc4` (ten cards, five
ranks in two suits) has 25.7 million nodes and 127,980 infosets; one DCFR
iteration touches 1e8 nodes and takes about 5 s, while an external-sampling
iteration touches 159 on average.

```
$ dune exec cfr-solver -- multi-es -g leduc4 -r dcfr,es,es-weighted -b 10000000000 --start 100000000
leduc-4p: 4 players, mean of 1 seed for the sampled runs

nash conv of the average strategy
 nodes touched         dcfr           es  es-weighted
     1.000e+08    2.231e+01    2.412e-01    2.449e-01
     1.000e+09    2.654e+00    4.078e-02    4.649e-02
     3.162e+09    4.321e-01    2.251e-02    2.833e-02
     1.000e+10    5.402e-02    1.253e-02    1.320e-02

                  cpu s  values (first seed)
dcfr             469.52  -0.094921 -0.066970 +0.020163 +0.141728
es               697.47  -0.093973 -0.065417 +0.017150 +0.142241
es-weighted      738.25  -0.093793 -0.065385 +0.016903 +0.142276
```

External sampling gets to DCFR's final 5.4e-2 at about 7e8 nodes, fourteen
times fewer, and is still ahead at 1e10, when DCFR has done 97 iterations.
Per node it is slower (14 million nodes a second against 21 million, since
sampled paths jump around a tree of several gigabytes), so in CPU time the
gap is about ten times rather than fourteen. The values agree to about 3e-3.
The process sat at about 4.8 GB.

![NashConv against nodes touched in four-player Leduc](img/es-leduc4.svg)

Measuring NashConv on a 25.7-million-node game needed a faster best response.
`Multi_br` used to walk the game through `G.node`, look up every strategy by
string key, and pick the best action of an infoset by evaluating the subtrees
under it, which then got evaluated again on the way back up. It now works on
the same flat tree as the solvers. One pass collects, for each of the
responder's infosets, the histories in it and the reach of everyone else. The
infosets are then sorted by how many of the responder's own decisions come
before them, deepest first, so that by the time an infoset picks its action
every decision of the responder below it is already made. Perfect recall is
what makes that order well defined. Same NashConv to twelve digits; eight-card
three-player Leduc went from 1.17 s to 0.028 s and four-player Leduc from
204 s to 12.4 s. The old version is kept in the tests as a reference and the
two are compared on random profiles.

## Baselines with three players

`Multi_mccfr.create ?baseline ?pooled` adds the VR-MCCFR history baselines
of the two-player samplers (see "Baselines in the generic samplers") to the
n-player external sampler. The two-player
version stores one baseline per tree edge as player 0's utility, which only
works because the game is zero-sum. Here a slot holds a vector, one
baseline per player, and a pass can learn it two ways. With `pooled:false`
(`vr-own`) the traverser's pass corrects and learns only the traverser's own
component, so each component sees one update per iteration. With
`pooled:true` (`vr-pooled`) every pass carries the whole value vector up the
tree: at the traverser's own nodes it is the strategy-weighted sum of the
children's vectors, at sampled nodes each component gets its own correction
`sum_c p(c) b_j(c) + u_j(a) - b_j(a)`, and every component is learned on
every pass, three times as many updates. Every component of the vector is an
unbiased estimate of that player's value under the current profile (the
traverser enumerates exactly, everything sampled is corrected before it is
learned), so the extra updates cost no bias.

Two checks hold it in place. On a two-player game lifted with
`Multi.Of_game`, pooled baselines reproduce `Mccfr`'s baselined external
sampling bit for bit (Kuhn and Leduc at rate 0.5, Leduc with the running
mean, vanilla and DCFR weighting): player 1's component is exactly the
negation of player 0's, which is the single zero-sum baseline. And the
n-player exact-increment test walks three-player Kuhn once per player,
computes each regret slot's expected increment `pi_-i(h) (v_i(ha) - v_i(h))`
and each strategy-sum slot's under the current profile, and checks 20,000
sampled passes from a warmed-up solver against it, for plain sampling, own
baselines, pooled baselines and the pooled running mean: every slot within
five standard errors.

The gain is smaller than with two players. NashConv on three-player Leduc,
mean of 3 seeds:

| nodes touched | es | vr-own | vr-pooled | vr-mean |
|---|---:|---:|---:|---:|
| 10^7 | 0.358 | 0.279 | 0.273 | 0.277 |
| 3x10^7 | 0.156 | 0.112 | 0.114 | 0.117 |
| 10^8 | 0.0805 | 0.0573 | 0.0540 | 0.0595 |
| 3x10^8 | 0.0467 | 0.0350 | 0.0358 | 0.0379 |
| 10^9 | 0.0304 | 0.0280 | 0.0268 | 0.0268 |

![NashConv by nodes touched in three-player Leduc, with and without baselines](img/leduc3-vr.svg)

```
$ cfr-solver multi-es -g leduc3 -r es,vr-own,vr-pooled,vr-mean -b 1000000000 --start 10000000 --seeds 3 --csv docs/data/leduc3-vr.csv --svg docs/img/leduc3-vr.svg
```

By nodes touched the baselines are 1.3x to 1.5x ahead between 10^7 and
3x10^8 nodes and only 1.13x at 10^9. Pooling lowers the measured variance
(below) but barely shows in NashConv. A baselined node costs 1.5x to 1.7x a plain one
(25.4 s for plain sampling over 10^9 nodes, 37.6 s own, 42.9 s pooled and 56.0 s for the running mean, whose count array is one more memory stream). Given the CPU of pooled baselines, plain external sampling
touches about 1.7x the nodes; reading its curve there, the baselines still win at 10^8 nodes
(0.054 against about 0.065), are about level at 3x10^8, and lose at 10^9
(0.027 against about 0.025).

Where does the variance sit? Summing the per-slot variance of a pass's
regret increments over all slots, from a solver warmed up for 2,000
iterations (2,000 passes per player): three-player Kuhn goes from 4.03
without baselines to 3.74 (own) and 3.49 (pooled), and three-player Leduc
with two ranks from 956 to 889 and 545. With 20,000 warmup iterations the
Leduc numbers are 651, 555 and 535. In Kuhn every chance event is the deal
at the root, and an infoset's regret increment depends on which of its
histories the deal picked. A baseline corrects values below the sampled
outcome, not the choice of history inside an infoset, so that part of the
variance stays. Leduc has the public card in the middle of the tree, which
is where the baselines have something to remove.

## Without the tree

Building the whole tree is what costs the 4.8 GB. `Lazy_mccfr` runs the same
external sampling with no tree at all: the game is a state with a `node`
function, a chance node is a function that draws from an RNG instead of a list
of outcomes, and regrets live in a hash table whose rows are created the first
time a pass reaches that infoset. `Lazy_mccfr.Of_multi` wraps any `Multi.S`
game, and on that wrapper the sampler matches `Multi_mccfr` bit for bit (same
nodes touched, regrets and average strategy under vanilla, DCFR and linear
weighting on three-player Kuhn and Leduc), so the table changes nothing but
memory and speed.

```
$ cfr-solver multi-lazy -g leduc3 -b 100000000 --nash-conv
leduc-3p, lazy sampler: 7354 infosets, 16851 slots
1.000e+08 nodes in 81.1 s, 1.234e+06 nodes/s
live heap 2 MB, peak heap 8 MB
nash conv 8.369e-02
$ cfr-solver multi-lazy -g leduc3 -b 100000000 --tree --nash-conv
leduc-3p, tree sampler: 7428 infosets, 17004 slots
1.000e+08 nodes in 2.9 s, 3.424e+07 nodes/s
live heap 12 MB, peak heap 14 MB
nash conv 8.369e-02
$ cfr-solver multi-lazy -g leduc4 -b 300000000
leduc-4p, lazy sampler: 96420 infosets, 218229 slots
3.000e+08 nodes in 275.3 s, 1.090e+06 nodes/s
live heap 20 MB, peak heap 68 MB
```

Four-player Leduc now fits in 20 MB of live heap instead of 4.8 GB, and at
3e8 nodes the sampler has met 96,420 of the 127,980 infosets. The price is
speed: 1.1 million nodes a second against 14 million on the tree. Walking
random paths through `Leduc_n.node` alone runs at 2.2 million nodes a second,
so about half the time goes to the game replaying the round's betting and
building the key string on every call, which the compiled tree does once. The
other half is hashing the key and allocating each node's value array.

## Which equilibrium

On the six-card deck CFR+ and DCFR end at different approximate equilibria.
`multi-select` runs both for a number of iterations and external sampling
(weighted averaging) with several seeds, then compares the end points with a
reach-weighted distance: for each player, the total variation between the two
strategies at each infoset, weighted by how often the infoset is reached under
either profile. It also builds the mix of the seeds. `Multi_profile.mix`
averages each player's strategies weighted by that player's own reach, which
plays exactly like picking one of the profiles at random for that player (the
test checks that the values come out as the mean).

```
$ dune exec cfr-solver -- multi-select -g leduc3-6 -n 5000 -b 3000000000 --seeds 5
          nash conv  values
cfr+      1.286e-03  -0.0009 -0.1943 +0.1952
dcfr      1.092e-02  -0.0518 -0.0231 +0.0749
es1       1.866e-01  -0.0930 -0.0116 +0.1047
es2       1.915e-01  -0.0648 +0.0396 +0.0251
es3       1.858e-01  -0.0718 -0.0135 +0.0852
es4       1.411e-01  -0.0719 +0.0089 +0.0630
es5       1.677e-01  -0.0853 +0.0087 +0.0766
es-mix    1.165e-01  -0.0779 +0.0063 +0.0716

nash conv of the mix of the first k seeds
  1  1.866e-01  -0.0930 -0.0116 +0.1047
  2  1.542e-01  -0.0790 +0.0138 +0.0652
  3  1.347e-01  -0.0771 +0.0053 +0.0718
  4  1.197e-01  -0.0760 +0.0061 +0.0698
  5  1.165e-01  -0.0779 +0.0063 +0.0716
```

The distances between CFR+ and DCFR are 0.12, 0.16 and 0.07 for the three
players. The sampled seeds are 0.025 to 0.062 from each other, 0.03 to 0.08
from DCFR and 0.10 to 0.19 from CFR+. So the seeds land in the same region as DCFR,
where the second player loses about 0.02 a hand, and not in CFR+'s, where they
lose 0.19. Mixing the seeds brings NashConv down from 0.19 to 0.12, and the
mix is 0.014 to 0.040 from the seeds, roughly half their distance from each
other, which is what noise around a single point looks like. With three players a mix of equilibria
is not in general an equilibrium, so this only says that the seeds have not
split between different ones. CFR+ is the odd one out.

---

[All write-ups](README.md) · Next: [Teams](teams.md)
