# River and turn subgames

## Hold'em subgames

`cfr-solver subgame` solves a heads-up spot from the river or the turn: a
board, a pot, a range for each player and a betting tree. With both ranges
random there are 1,081 hands each on a river, so walking one history per deal
the way `Cfr.Make` does would mean 1,081^2 deals through every node. The
subgame solver works on the public tree instead (Johanson et al. 2011, 2012):
one node per betting sequence, and at each node a vector with one regret per
hand of the player to act. A walk carries one reach vector per player and
returns one value per hand, so an iteration touches every node once.

```
$ cfr-solver subgame --board "Qs Jh 8d 5c 2s" --pot 6 --limit 1 -n 1000
river Qs Jh 8d 5c 2s, pot 6, limit 1, cap 4
oop 1081 hands, ip 1081 hands, 10 decision nodes

exploitability, % of the pot
iterations      dcfr
         1 2.923e+01
        10 1.286e+00
       100 3.290e-02
      1000 1.333e-03
  time (s)      0.61

dcfr strategy, oop value -0.0822 (pot 6)
  oop -             x 0.569  b1 0.431
  ip  x             x 0.356  b1 0.644
  oop xb1           f 0.181  c 0.667  b2 0.152
  ip  xb1b2         f 0.232  c 0.618  b3 0.150
  oop xb1b2b3       f 0.180  c 0.597  b4 0.223
  ip  xb1b2b3b4     f 0.155  c 0.845
  ip  b1            f 0.162  c 0.598  b2 0.240
  oop b1b2          f 0.234  c 0.617  b3 0.149
  ip  b1b2b3        f 0.176  c 0.610  b4 0.214
  oop b1b2b3b4      f 0.142  c 0.858
```

That is fixed-limit betting with a pot of 6 and bets of 1, both ranges
random, and DCFR. The table is trimmed to every tenfold; the real one prints
four checkpoints per decade. Each row of the strategy is a public node with the actions' frequencies weighted by how often
each hand gets there, so `xb1b2` is the second player facing a check-raise.
With identical ranges the first player loses 0.08 chips a hand to position.
`--oop` and `--ip` take ranges like `TT+, AQs+, KQ, QJs:0.5`, `--json` writes
the strategy of every hand at every node, and `-a cfr,cfr+,lcfr,dcfr` runs
several algorithms side by side:

![Exploitability against iterations on a fixed-limit river](img/river.svg)

After 4,000 iterations, as a share of the pot: CFR 4.4e-2%, linear CFR
2.3e-3%, CFR+ 4.2e-4% and DCFR 8.9e-5%. The ranking matches Leduc except
that DCFR finishes ahead of CFR+ here.

**Exact values.** `--exact` also writes the river as an ordinary game (chance
deals every compatible pair of hands, weighted by the ranges) and solves its
sequence-form LP in exact rationals with the simplex from
[Exact equilibria](exact.md). That only fits small ranges, since the
payoff matrix has one entry per pair of hands per leaf:

```
$ cfr-solver subgame --board "Qs Jh 8d 5c 2s" --pot 6 --limit 1 -n 1000 --exact \
    --oop "QQ+, AJs+, KJs, JTs, T9s, 98s, 55, 22, A5s:0.5" \
    --ip "JJ+, AQ, KQs, QJs, JTs, 88, 76s:0.5"
river Qs Jh 8d 5c 2s, pot 6, limit 1, cap 4
oop 47 hands, ip 45 hands, 10 decision nodes, 0.0 MB
...
      1000 1.059e-03
...
dcfr strategy, oop value -0.1580 (pot 6)
...
exact LP: 612 + 586 sequences, 30293 payoff entries, 2.41 s
  oop value -3948144804608/24987782611407
  oop value -0.1580030076, dcfr is off by 8.85e-06
  LP strategy exploitability 7.633e-15% of the pot
```

The last line maps the LP's strategy back onto the public tree
(`Subgame.of_strategy`) and measures it with the vector best response, so two
independent solvers agree: the LP's equilibrium is unexploitable to rounding
in the O(n) showdown evaluator, and DCFR's value after 1,000 iterations is
within 9e-6 chips of the exact one. Twice its exploitability bounds that
distance, and its exploitability is 1.06e-3% of 6 chips, about 6.4e-5.

**Showdowns in O(n).** At a showdown each of my hands is worth
`win x (opponent reach below me - opponent reach above me)`, counting only
opponent hands that share no card with mine. Both players' hands are sorted by
strength once per board, so one sweep up and one sweep down give the two sums
for every hand. Card removal is inclusion-exclusion: while sweeping, keep the
total reach and the reach per card (52 floats), and a hand with cards a and b
subtracts the mass on a and on b. A fold is the same without the sort, plus the
reach of the identical combo, which got subtracted twice. Done naively that is
1,081^2 comparisons per showdown.

**The turn.** A turn subgame deals the river as a chance node: 48 cards, each
with its own copy of the river tree and its own sorted order. In a child, hands
holding that card get zero reach, and a hand's value is the average over the 44
river cards it doesn't block (52 minus 4 board cards minus 4 hole cards). With
fixed-limit betting that is 4,330 decision nodes. An iteration takes 0.28 s with random ranges,
and the solve peaks at 523 MB.

![Exploitability against iterations on a fixed-limit turn](img/turn.svg)

After 300 iterations: CFR 0.82% of the pot, CFR+ 0.056%, linear CFR 0.047%
and DCFR 0.018%. Linear CFR, which stalled on Leduc, catches CFR+ here.

**Speed.** `dune exec ./bench/bench.exe` times DCFR iterations with both ranges
random (Ryzen 7 7800X3D, one core). The first version took 0.87 ms per river
iteration and 401 ms per turn iteration. Building with `-unsafe` cut 27%, so
bounds checks were most of the overhead. The inner loops of `lib/subgame.ml`
now use unchecked index operators, `a.!(i)` for float arrays and `a.%(i)` for
int arrays, declared as `external` so the compiler keeps the unboxed float
array access, and the rest of the library stays checked. With the loop
invariants hoisted it runs 0.59 ms on the river and 277 ms on the turn, 32%
and 31% faster. Every index in those loops is a hand below the side's count or
a card below 52 by construction, and the test suite passes unchanged.

## Making the turn smaller

A turn tree is 44 to 48 copies of a river tree, and with random ranges its
regrets and strategy sums take 203 MB in doubles. Three things cut that down,
and one more trades exactness for size on purpose.

**Suit isomorphism.** On Ks 9s 5s 2s nothing distinguishes hearts, diamonds and
clubs, so the 7h river and the 7d river are the same game with two suits
renamed, as long as both ranges treat the suits alike too. The solver finds the
suit permutations that fix the board and both ranges' weights (6 here, 2 on a
two-tone board like Ks 9s 5d 2d, only the identity on a rainbow board or with a
random-weighted range), solves one river per class of cards and maps the
values of each other river card back through the permutation. On a monotone
turn that is 22 river trees instead of 48:

| Ks 9s 5s 2s, both ranges random | decision nodes | regrets + sums | ms per iteration |
|---------------------------------|---------------:|---------------:|-----------------:|
| every river card                | 4,330          | 203.2 MB       | 241              |
| one card per suit class         | 1,990          | 93.4 MB        | 126              |
| same, 32-bit floats             | 1,990          | 46.7 MB        | 127              |

Copying values is only exact if the strategies above the chance node are
symmetric too, so that the reach coming into the 7h river is the 7d river's
with suits swapped. In exact arithmetic CFR keeps a symmetric start symmetric,
but floating point doesn't: without folding, on Ks 9s 5s 2s with real ranges,
two hands that differ only by a heart/diamond swap drift apart from 4e-16 after
one iteration to 0.01 after five, and from the second iteration on the folded
and unfolded runs disagree completely at a node where the regrets tie. So the solver ties them: after
each regret update, hands in the same orbit get the orbit's mean regret (and
are left alone when they already agree, because (x + x + x) / 3 does not always
round back to x). That makes it CFR on the game where symmetric hands share a
strategy, which by symmetry still contains an equilibrium of the real game.
Postflop-solver folds the same way but only swaps the values, relying on the
reach being symmetric. The tests solve the same spots folded and unfolded
(turn, and a flop with two nested chance levels) and compare every hand's
strategy at every real node, river cards included, to 1e-9.

**32-bit floats.** `--single` stores regrets and strategy sums in float32
bigarrays, half the memory for 1 to 4% more time per iteration. The walk
still computes in doubles. After two iterations the strategies match the
double run to 3e-8, but the runs then drift apart wherever a hand is
indifferent between actions, the same tie amplification as above. They are
different trajectories with the same exploitability (within 1% after 30
iterations, and after 100 the float32 run happened to be lower).

**Skipping dead subtrees.** In an alternating pass the walk only needs values
for the player being updated, and those values are linear in the opponent's
reach. When no opponent hand reaches a node with positive probability every
value below it is zero and no regret can change, so the walk skips it and only
adds the updating player's strategy sums on the way down. The result is bit
for bit the same as without skipping (tested over 40 iterations of CFR+ and
DCFR, regrets, averages and best responses). It helps less than I hoped: with
real ranges on Qs Jh 8d 5c it skips about 530 subtrees per iteration and goes
from 19.9 to 17.9 ms an iteration, and with random ranges almost every line has
some hand that reaches it.

**Regret-based pruning.** `-a cfr-rbp` and `-a lcfr-rbp` add interval
regret-based pruning (Brown and Sandholm, NeurIPS 2015) to vanilla and linear
CFR. Skipping dead subtrees only drops lines the opponent never reaches. RBP
also drops lines the updating player never takes: when every hand has a
negative regret on an action and some other action positive, regret matching
plays it with probability zero, nothing below it can affect anyone, and the
walk can leave it alone until its regret could have turned positive. Each
iteration the solver checks that with a bound. For every hand, the action's
regret plus, over the skipped iterations, the most the hand could have won
below the action minus what it got at the node, has to stay at or below zero.
The most a hand can win is a sum over the opponent hands that reach the node:
the largest payoff in the subtree when a card is still to come, and when none
is, the most it can take from that particular hand (the biggest showdown pot
from a hand it beats, the biggest fold from a hand it loses to).

While an action is pruned the solver keeps three running sums: the opponent's
reach, the node's value and the bound. When the bound fails, one walk with the
summed reach catches up every skipped iteration at once, playing a best
response below the action, which is what keeps CFR's regret bound in the
paper. One walk is enough because everything below a pruned action is frozen
for the whole window: the player never goes there, so the opponent's regrets
below can't change either, and the values below are linear in the opponent's
reach at the top. The opponent's strategy sums below are deferred the same
way and added before anything reads the averages. Linear CFR multiplies every
regret by the same factor, which folds into the sums as a running scale. CFR+
and DCFR treat negative regrets differently from positive ones, so the solver
refuses RBP with them.

It works, and on these spots it saves between nothing and 11% of the time:

```
$ cfr-solver subgame --board "Qs Jh 8d 5c" --pot 10 --stack 50 --cap 2 \
    --oop "TT+, AQ+, KQs, QJs, JTs, T9s, 98s" --ip "88+, AJ+, KQ, QJs, JTs, A5s" \
    --bets 0.33,0.75,1.5 --all-in -a cfr,cfr-rbp,lcfr,lcfr-rbp -n 1000
```

| spot (vanilla CFR unless noted)                        | pruned/it | plain  | RBP    | exploitability, plain / RBP |
|--------------------------------------------------------|----------:|-------:|-------:|----------------------------:|
| limit turn Qs Jh 8d 5c, real ranges, 2,000 it          | 320       | 26.4 s | 23.4 s | 0.194% / 0.199%             |
| no-limit turn above, 1,000 it                          | 383       | 22.3 s | 20.8 s | 2.64% / 2.60%               |
| no-limit turn above, linear CFR, 1,000 it              | 293       | 31.1 s | 31.4 s | 0.111% / 0.120%             |
| no-limit river Qs Jh 8d 5c 2s, random ranges, 3,000 it | 2.1       | 4.10 s | 4.54 s | 0.501% / 0.493%             |

The limit turn alternated the two solvers in blocks of 100 iterations, which
is the only way I found to get stable numbers on this machine: from about
iteration 400 on, every block with pruning was faster, 13.0 against 11.2 ms an
iteration by the end. The no-limit turn ran back to back, twice; the other run
gave 23.8 against 21.5 s for CFR and 35.7 against 34.2 s for linear CFR, so
the linear CFR difference is noise.

In vector form an action can only be pruned when the whole range has given it
up, so a window lasts as long as the hand closest to taking the action again: about 4 iterations over the first 512 on the no-limit turn, and
on a small no-limit river 7 at 1,000 iterations and 21 at 16,000. Most of what
gets pruned is small river subtrees, where the bound costs about as much as
the walk it saves. The paper's order-of-magnitude speedups are for scalar CFR,
where every infoset is one hand and gets its own window. The exploitability
curves track the plain runs within 20% either way the whole time.

**Hand-strength buckets.** `cfr-solver buckets` merges hands into buckets
inside the solver itself: on the turn by E[HS^2] (the mean over river cards of
squared hand strength against a random hand), on each river by hand strength,
both clustered with the optimal 1D k-means from the Leduc experiments. Hands in
a bucket share one regret and one strategy-sum entry, but the tree, the
showdowns and the best response stay per hand, so the exploitability printed is
the exact one in the full turn tree. Nothing has to be lifted.

```
$ cfr-solver buckets --board "Qs Jh 8d 5c" --pot 4 --limit 1 -n 300 \
    --oop "22+, A2s+, K9s+, QTs+, JTs, T9s, 98s, A9o+, KTo+, QJo" \
    --ip "22+, A2+, K5+, Q8+, J8+, T8+, 97s+, 86s+, 75s+" \
    --sizes 2,4,8,16,32,64,128 --svg docs/img/buckets.svg
```

![Exploitability in the exact turn tree against buckets per street](img/buckets.svg)

230 hands against 477, 300 DCFR iterations each, exploitability as a share of
the pot:

| buckets | turn only | river only | both    | MB (river only) |
|--------:|----------:|-----------:|--------:|----------------:|
| exact   | 1.40e-2   | 1.40e-2    | 1.40e-2 | 63.7            |
| 2       | 4.05      | 5.57       | 9.85    | 0.51            |
| 8       | 1.25      | 7.15e-1    | 1.82    | 1.58            |
| 32      | 1.23e-1   | 6.51e-2    | 1.66e-1 | 5.74            |
| 64      | 2.33e-2   | 4.17e-2    | 4.22e-2 | 6.73            |

The memory is all on the river: 44 river trees against one turn street, so
bucketing the turn saves nothing and only costs accuracy. River buckets are
the trade worth making, 64 buckets for a tenth of the memory at three times
the exact solve's exploitability (still 0.04% of the pot). Past 64 nothing
changes, because k-means stops at the number of distinct values: on a rainbow
turn no flush is possible, so hands that differ only in suits get the same
strength and share a bucket whatever k is. River and both coincide there on
the chart.

Merging hands raises a weighting question that perfect recall hides. The
regret of a bucket is the sum of its hands' counterfactual regrets, and each
hand's has to be weighted by the probability of being dealt it, its range
weight; summing the vector values unweighted fails the test against the scalar
solver. The tests write the same bucketed game as a `Game.S` whose infoset
keys are bucket labels and check that `Cfr.Make`'s current strategy matches
the vector solver's at every hand and node, for turn buckets, river buckets
and both, under CFR, CFR+ and DCFR. They compare current strategies rather
than averages on purpose: `Cfr.Make` adds to the strategy sum once per
history, which under imperfect recall overweights hands that have more
compatible opponent hands. The vector solver weights each hand by its reach
including the deal, the way a chance-sampled CFR would in expectation.

**Distribution-aware turn buckets.** E[HS^2] squeezes a hand's 46 possible
river outcomes into one number, and very different hands land on the same
one. On Qs Jh 8s 5c, 7s6s (a flush draw and an open-ended straight draw) and
Ac5s (a weak pair) both have E[HS^2] = 0.330. The draw's median river strength
is 0.108 and about a quarter of its rivers give it 0.946 or more; the pair sits
between 0.454 and 0.619 on half its rivers. The two distributions are 0.27
apart in EMD. Johanson et al. (AAMAS 2013) cluster hands on histograms of
their next-street strength under the earth mover's distance instead, and
Ganzfried and Sandholm (AAAI 2014) go one step further and build the histogram
over the next street's clusters, with the distance between clusters as the
ground distance.

`--features` picks the turn feature:

- `ehs2`: E[HS^2] with optimal 1D k-means, as before.
- `histN`: the river hand strength in N equal bins, k-medians under EMD (the
  same code as the Leduc experiments).
- `emd`: no bins. Every hand has exactly 46 equally likely rivers, so its
  distribution is 46 sorted numbers, its quantile function. In one dimension
  EMD (Wasserstein-1) is the integral of |F^-1 - G^-1|, so it becomes the mean
  absolute difference of the sorted vectors, an L1 distance, and the
  coordinate-wise weighted median of sorted vectors is again sorted. k-medians
  in that space is exact EMD k-medians with no rounding into bins.
- `potN`: each river's hands are first split into N clusters by optimal 1D
  k-means on hand strength (the squared-L2 equity clustering these papers use
  on the last street), every river value is replaced by its cluster's mean,
  and then the same quantile k-medians runs. With one-dimensional river
  clusters the ground distance between two of them is the distance between
  their means, so this is exactly the potential-aware EMD.

Identical distributions are merged before clustering and weighted by their
count, which takes a full turn range of 1,128 hands down to 86 points on Qs
Jh 8d 5c and 274 on Qs Jh 8s 5c, and the clustering to well under a second. It also guarantees that two
hands with the same distribution share a bucket. That turned up a small bug:
E[HS^2] summed over the rivers in deck order gave two hands with identical
distributions values that differ in the last bit, so on Qs Jh 8d 5c there were
87 distinct E[HS^2] values for 86 distinct distributions and k-means could
split them. It is now summed over the sorted distribution. None of the numbers
in the table above moved.

```
$ cfr-solver buckets --board "Qs Jh 8s 5c" --pot 4 --limit 1 -n 300 \
    --oop "22+, A2s+, K9s+, QTs+, JTs, T9s, 98s, A9o+, KTo+, QJo" \
    --ip "22+, A2+, K5+, Q8+, J8+, T8+, 97s+, 86s+, 75s+" \
    --sizes 2,4,8,16,32,64 --features ehs2,hist50,emd,pot8 --turn-only \
    --svg docs/img/turn-buckets-twotone.svg
```

![Exploitability against turn buckets for four features, two-tone turn](img/turn-buckets-twotone.svg)

Turn buckets only, rivers exact, same ranges and 300 DCFR iterations,
exploitability in the exact tree as a share of the pot. The exact solve is at
0.0140% on the rainbow turn and 0.0188% on the two-tone one.

| buckets | rainbow ehs2 | hist50 | emd    | pot8   | two-tone ehs2 | hist50 | emd    | pot8   |
|--------:|-------------:|-------:|-------:|-------:|--------------:|-------:|-------:|-------:|
| 2       | 4.05         | 5.02   | 5.02   | 5.02   | 4.49          | 4.88   | 4.77   | 4.77   |
| 4       | 2.22         | 2.04   | 1.49   | 2.93   | 2.18          | 2.07   | 1.91   | 2.87   |
| 8       | 1.25         | 0.818  | 0.790  | 0.849  | 1.13          | 0.998  | 0.916  | 0.935  |
| 16      | 0.434        | 0.218  | 0.233  | 0.406  | 0.525         | 0.232  | 0.259  | 0.499  |
| 32      | 0.123        | 0.0556 | 0.0424 | 0.0550 | 0.269         | 0.125  | 0.129  | 0.159  |
| 64      | 0.0233       | 0.0348 | 0.0233 | 0.0255 | 0.105         | 0.0496 | 0.0533 | 0.0679 |

From 4 to 32 buckets, exact EMD and the 50-bin histograms beat E[HS^2] on
both boards, by about 2x at 16 and 32 buckets, and on the two-tone turn, where
flush draws make the distributions bimodal, the 2x gap is still there at 64.
With 2 buckets E[HS^2] is better, as it was in Leduc; my guess is that a single
split should go by expected strength, and EMD spends it on shape. Exact EMD
and 50 bins trade places: EMD is ahead at 7 of the 12 sizes, so the bins cost
a little but not much. Eight river clusters give up part of the gain at 4 and
16 buckets, which fits rounding river strength to 8 values before the turn
clustering sees it. On the rainbow turn the features nearly meet at 64, since
the whole range there has only 86 distinct distributions. The rainbow chart is
`docs/img/turn-buckets.svg`.

## Bet sizes and action translation

No-limit trees are built from bet sizes as fractions of the pot, raise sizes as
fractions of the pot after calling, an optional all-in, a cap on bets per
street and the effective stack (`lib/bet_tree.ml`). Sizes that would exceed the
stack become all-in and duplicates merge, so `--stack 35 --bets 0.5,1` in a
pot of 10 gives a 10-chip bet one raise, to all-in, because a pot raise to 40
gets clamped.

Every tree is an abstraction of a game where any size is allowed, and a solver
has to answer sizes it never planned for. Action translation maps an off-tree
bet x (as a fraction of the pot) onto the nearest sizes A < x < B in the tree,
going to A with probability f(x). Three mappings:

- nearest: whichever of A and B is closer,
- arithmetic: f = (B - x) / (B - A),
- pseudo-harmonic (Ganzfried and Sandholm, 2013):
  f = (B - x)(1 + A) / ((B - A)(1 + x)).

The pseudo-harmonic one comes from a toy game where the caller should call a
bet of x with probability 1 / (1 + x). Mixing the right calling frequencies at
A and B with weight f gives exactly 1 / (1 + x), and the tests check that
identity on a grid.

`cfr-solver translate` solves a river with bets of half pot and pot, then for
each x builds the tree where either player may also bet x, translates the
strategy into it and measures its exploitability there.

```
$ cfr-solver translate --board "Qs Jh 8d 5c 2s" --pot 10 --stack 100 -n 2000 \
    --grid 0.25,2,0.025 --svg docs/img/translation.svg
```

![Exploitability of a translated strategy against the off-tree bet size](img/translation.svg)

Both ranges are random and the solved tree is at 0.0021% of the pot. Between
the two sizes, pseudo-harmonic peaks at 0.17% of the pot (x = 0.675),
arithmetic at 0.36% and nearest at 2.4% (x = 0.75, where it switches from
calling like a half-pot bet to calling like a pot bet). Outside [0.5, 1] every
mapping sends x to the nearest size and the curves coincide; an overbet of 2
pots costs 8.5% of the pot, which is what not having a large size in the tree
costs.

Translating is more than renaming nodes. Under a randomized mapping the
translated player draws A or B once and then plays that subtree, and the
behaviour that matches is a mixture weighted by that player's own reach in
each subtree, not the plain average of the two strategies: mixing has to
happen on realization plans, and turning the mixture back into a behaviour
strategy brings in the reach. `Subgame.translate` carries one list of belief
nodes per player.
The player who acted follows the abstract action they took, and the other
player follows the mapping. A test checks that the game value is linear in f
for a fixed opponent, which only holds with the reach weights. Stacks get in
the way too: after a 0.75 bet the pot-sized re-raise is clamped to all-in, but
after a 0.5 bet it isn't, so an abstract action can be missing from the real
tree. Then the player bets the closest legal size, or calls if no bet is left,
the way a bot playing a translated strategy would.

`cfr-solver betsizes` asks which sizes to keep. The full tree here has bets of
0.25, 0.33, 0.5, 0.75, 1, 1.5 and 2 pots for both players (44 decision nodes).
Each abstraction is solved on its own with 2,000 DCFR iterations, then
translated pseudo-harmonically into the full tree:

| bet sizes (pot)      | decisions | oop value | own tree (% pot) | full tree (% pot) |
|----------------------|----------:|----------:|-----------------:|------------------:|
| 1                    | 8         | -0.3556   | 9.7e-4           | 20.9              |
| 0.5                  | 8         | -0.2866   | 1.1e-3           | 27.1              |
| 0.5, 1               | 14        | -0.3163   | 2.1e-3           | 13.3              |
| 0.33, 0.75           | 14        | -0.2849   | 1.3e-3           | 15.4              |
| 0.33, 0.75, 1.5      | 20        | -0.2962   | 2.0e-3           | 2.99              |
| 0.25, 0.5, 1, 2      | 26        | -0.2922   | 2.2e-3           | 0.26              |
| all seven            | 44        | -0.2940   | 2.8e-3           | 2.8e-3            |

The largest size decides it. Every abstraction without an overbet loses more
than 13% of the pot in the full tree, because a 2-pot bet gets answered like a
pot bet. Adding 1.5 cuts that to 3%, and 0.25, 0.5, 1 and 2 cuts it to 0.26%
with 26 decision nodes instead of 44. The value column barely moves (the pot is
10, so -0.29 is about 3% of it), which is why picking sizes by value alone
would miss this.

## Re-solving the river

A turn solve can be a blueprint: a strategy computed ahead of time, maybe in
an abstraction, that gets refined once the river card is known. Fixing the
blueprint everywhere except one river subtree and solving that subtree again
from the ranges that reach it sounds safe, but it is not. The new river
strategy is an equilibrium of the river given those ranges, and the opponent
is free to reach the river with a different range once our river play
changes. Burch, Johanson and Bowling ("Solving Imperfect Information Games
Using Decomposition", AAAI 2014) fix this with a gadget: before the river
starts, each opponent hand may take a fixed payoff instead of playing, namely
its counterfactual best-response value against the blueprint on that river.
At an equilibrium of that game no opponent hand gains anything from the new
strategy, so the stitched strategy can only become less exploitable.

`Subgame.roots` lists every river root of a turn tree with the pot and both
players' reach, `restrict` and `graft` move strategies between the turn tree
and a river tree, `cbv` gives each hand's counterfactual best-response value,
and `Subgame.gadget` adds the opt-out to a river solve. In the vector solver
the gadget is one two-action regret matcher per opponent hand that scales the
opponent's reach at the root. Every hand in the opponent's turn range gets
one, including hands the blueprint never brings to that river: the gadget's
entry distribution is the probability that the opponent could reach the root
if it tried, not the probability that it does.

Two refinements change what the gadget asks for. Max-margin (Moravcik,
Schmid, Ha, Hladik and Gaukrodger, AAAI 2016) maximizes the smallest margin,
the amount by which an opponent hand's value drops below its blueprint value,
instead of only keeping every margin non-negative. As a gadget the opponent
picks which hand to start the river with, and its payoff is shifted by that
hand's alternative. In the vector solver that is one regret matcher over all
of the opponent's hands; a hand picked with probability q enters with reach
q / m, where m is the resolver's reach that does not collide with it, so
margins are compared per unit of reach. Reach (Brown and Sandholm, "Safe and
Nested Subgame Solving for Imperfect-Information Games", NeurIPS 2017) raises
each alternative by a gift: if on the way to this river the opponent passed
up a fold that was worth more than the line it took, the difference is value
it has already given away, and the river may give some of it back. Gifts only
come from folds, since those values cannot move when other rivers are
re-solved, and each gift is split over every river below the decision in
proportion to the resolver's reach there, so their sum can never exceed it.
`Subgame.gifts` computes them on the turn tree and `Subgame.prepare` builds
the augmented river game for any of the five methods.

`cfr-solver resolve` solves a turn blueprint, re-solves all 432 rivers on the
limit turn with every method, and measures the stitched strategies in the
exact turn tree:

```
$ cfr-solver resolve --board "Qs Jh 8d 5c" --pot 4 --limit 1 -n 500     --oop "22+, A2s+, K9s+, QTs+, JTs, T9s, 98s, A9o+, KTo+, QJo"     --ip "22+, A2+, K5+, Q8+, J8+, T8+, 97s+, 86s+, 75s+"     --blueprint 10,30,100,300 --river-buckets 16 --svg docs/img/resolve-buckets.svg
```

![Exploitability of the blueprint and of the stitched strategies](img/resolve-buckets.svg)

DCFR everywhere, 500 iterations per river (twice per river for the gadgets,
once per player), exploitability as a share of the pot. Exact blueprint:

| blueprint iterations | blueprint | unsafe | resolve | maxmargin | reach-resolve | reach-maxmargin |
|---------------------:|----------:|-------:|--------:|----------:|--------------:|----------------:|
| 10                   | 10.3      | 3.03   | 6.67    | 4.48      | 6.67          | 4.48            |
| 30                   | 0.848     | 0.392  | 0.654   | 0.569     | 0.649         | 0.563           |
| 100                  | 0.0898    | 0.0844 | 0.0689  | 0.0596    | 0.0687        | 0.0587          |
| 300                  | 0.0140    | 0.0311 | 0.0124  | 0.0105    | 0.0117        | 0.0101          |

Blueprint with 16 hand-strength buckets on every river:

| blueprint iterations | blueprint | unsafe | resolve | maxmargin | reach-resolve | reach-maxmargin |
|---------------------:|----------:|-------:|--------:|----------:|--------------:|----------------:|
| 10                   | 11.9      | 4.37   | 8.67    | 6.79      | 8.66          | 6.79            |
| 30                   | 1.12      | 0.681  | 0.889   | 0.795     | 0.887         | 0.790           |
| 100                  | 0.241     | 0.270  | 0.183   | 0.165     | 0.182         | 0.162           |
| 300                  | 0.224     | 0.495  | 0.167   | 0.152     | 0.167         | 0.152           |

Every gadget improved every blueprint, and max-margin beat resolve every
time, by 9 to 33%. Reach gifts matter much less: at 300 exact iterations they
take 6% off resolve and 3% off max-margin, everywhere else under 2%, and at
10 exact iterations reach-resolve comes out 0.04% worse than resolve. The gifts are small because
each river is one of 44 below a chance node and gets 1/44 of the gift, which
is what Brown and Sandholm saw too: their "not split" variant, which gives
every subgame the whole gift and drops the guarantee, did much better than
the safe split. Unsafe re-solving does better on bad blueprints, since it
throws the blueprint's river away and keeps only the ranges, but once the
blueprint is good it makes things worse: 2.2x on both 300-iteration
blueprints. With 16 river buckets the blueprint has stalled by 100
iterations (0.24% and then 0.22% of the pot), and reach-maxmargin takes 32%
off that. All of this needs the gadget game to be solved; 500 iterations per
river is enough here. Each gadget method takes 80 to 110 s for its 864 river
solves on one core, unsafe about 55 s. The exact-blueprint chart is
`docs/img/resolve.svg`.

---

[All write-ups](README.md) · Next: [Card abstraction](abstraction.md)
