# Monte Carlo CFR

## Parallel Monte Carlo CFR

External sampling looks embarrassingly parallel: given the regrets, every
traversal is independent. The catch is that the regrets are what every
traversal reads. `Parallel.Make (G)` runs MCCFR on several OCaml 5 domains in
one of two modes.

**Shared tables** (the default). Every domain reads and writes one regret
table with no locks, the way multithreaded blueprint solvers do it. Two domains
can update the same regret at the same moment and one increment gets lost. In
OCaml 5 that is a data race with defined behaviour (no torn floats, no memory
unsafety), and on Leduc it costs nothing measurable. Strategy sums never feed
back into play, so they are not shared: each domain accumulates its own and
they are added up when the run ends, the way per-CPU counters work. That halved
the writes to shared cache lines and took 8 domains from 0.67 s to 0.54 s on a
4-million-iteration run. With more than one domain the result is not
reproducible.

**Private tables** (`--private`). Each domain runs `--batch` iterations on its
own copy of the tables, then the domains meet at a barrier and merge,
`master += sum_j (table_j - master)`, each domain merging its own stripe of
slots, and everyone copies the master back. The result is deterministic for a
given seed, domain count, batch and sequence of `run` calls, and nothing races.
The price is staleness: a domain plays a strategy that has not seen the other
domains' last batch, and regret matching on stale regrets converges more slowly
(the regret bound grows with the square root of the delay).

```
$ cfr-solver scale -g leduc -n 4000000 --svg docs/img/scale.svg
```

![Exploitability against iterations for serial, shared and private parallel MCCFR on Leduc](img/scale.svg)

The chart counts iterations summed over domains, so a mode that loses nothing
to parallelism sits on the serial line. The shared runs do. Private tables on 8
domains with batches of 1,000 end 8 times more exploitable after the same 4
million iterations.

Wall time for those 4 million iterations, one uninterrupted run each, on a
Ryzen 7 7800X3D (8 cores, 16 threads) under Windows. The first pair of columns
pins the process to one logical CPU per core (`start /affinity 5555`), the
second lets Windows schedule it.

| config      | pinned (s) | speedup | default (s) | speedup | exploitability |
|-------------|-----------:|--------:|------------:|--------:|---------------:|
| serial      | 2.25       | 1.00    | 2.25        | 1.00    | 6.44e-3        |
| shared x2   | 1.30       | 1.73    | 1.37        | 1.64    | 6.14e-3        |
| shared x4   | 0.75       | 2.99    | 1.00        | 2.25    | 7.02e-3        |
| shared x8   | 0.47       | 4.75    | 0.61        | 3.68    | 8.09e-3        |
| private x8  | 0.33       | 6.83    | 0.56        | 4.00    | 5.45e-2        |

Shared tables flatten out past 4 domains because Leduc's whole regret table is
672 floats (5.4 KB) and every domain writes all of it, so the cores spend their time
passing cache lines back and forth. Private tables scale almost linearly and
give it all back in staleness. On a game this small, shared tables win at any
fixed wall time. Unpinned, Windows often puts two domains on the two threads of
one core: fully independent solvers with no shared data at all hit the same
ceiling (1.6x on 2 domains), so that part is the scheduler, not the solver.

Two fixes came before any of this scaled. `Random.State` keeps its state in a
32-byte bigarray allocated with `malloc`, so two domains' generators can land
on one cache line, and two domains drawing random numbers ran 3 times slower
than one. The solver now uses its own SplitMix64 (`lib/rng.ml`) with the state
in a 64-byte `Bytes` that each domain allocates for itself. And one tuple
allocated per iteration was enough to stall every domain, because OCaml 5
minor collections stop the world. The walks and the iteration loop allocate
nothing now.

The domains are spawned once. `lib/pool.ml` keeps worker domains parked on a
condition variable between calls; `Parallel.run` hands every worker the same
job, runs its own share on the calling domain and waits for the rest. Worker j
is always the same domain, so the tables it allocated on its first run stay
where they are. Before the pool, every `run` call spawned and joined its
domains. Splitting 4 million iterations into 400 calls on 8 domains
(`dune exec ./bench/bench.exe`) cost 15.9 ms a call before and 1.9 ms after,
and about 1.6 ms of that is the work itself.

## Weighted Monte Carlo CFR

`-w lcfr`, `-w dcfr` and `-w cfr+` apply the full-tree discounts to the sampled
solvers once every `--batch` iterations (discounting per interval of
iterations is how Pluribus did it). On Leduc it mostly hurts. Mean
exploitability of external sampling over 8 seeds, discounting every iteration:

| iterations | none   | lcfr   | dcfr   | cfr+   |
|-----------:|-------:|-------:|-------:|-------:|
| 1,000      | 0.759  | 0.597  | 0.677  | 0.717  |
| 10,000     | 0.158  | 0.140  | 0.195  | 0.193  |
| 100,000    | 0.0467 | 0.0481 | 0.0634 | 0.0626 |
| 1,000,000  | 0.0129 | 0.0150 | 0.0207 | 0.0207 |

Linear weighting helps early and the advantage is gone by 100,000 iterations.
DCFR and CFR+ end 60% worse. Both cut negative regrets (DCFR halves them, CFR+
zeroes them), and with sampled regrets that is not neutral: a noisy negative
estimate gets cut while a noisy positive one is kept, so the regrets drift
upward. Discounting only the first 10,000 or 100,000 iterations, as Pluribus
did early in training, came out the same as no discounting at 1 million.
Outcome sampling shows the same pattern.

## Baselines in the generic samplers

`Mccfr.Make` takes `?baseline:r` for both samplers (`vr-es` and `vr-os` on
the command line). The game tree is built up front, so the baselines need no
hashing: `create` walks the tree once and gives every chance and decision
node an offset into one flat array, one slot per action, and each
traversal walks the mirror alongside the tree. Outcome sampling uses the same
corrected values as the phantom sampler. External sampling only samples at
chance and opponent nodes, so that is where the correction goes: a node
returns `sum_c p(c) b(c) + u(a) - b(a)` for the sampled outcome a, and the
traverser's own nodes still enumerate every action exactly. Baselines are
stored as player 0's utility, so both traversals train the same table.

The order of the update is a flag here too, and the default is the textbook
one: correct first, then learn. That keeps each traversal's regret increment
an unbiased estimate of the full-width increment, and the existing test that
compares 20,000 sampled increments against the exact ones passes for both
samplers on Kuhn and Leduc. With `~eager:true` the same test finds slots more
than five standard errors off on Leduc for both samplers, which is the bias
described above, measured. Eager is also worse on Leduc (3 seeds, 10^6
iterations: 0.0256 against 0.0215 for outcome sampling, 0.0092 against 0.0070
for external sampling).

Mean exploitability over 4 seeds on Leduc, baselines with rate 0.5,
discounts applied every iteration:

| | 10^4 | 10^5 | 10^6 | 10^7 |
|---|---:|---:|---:|---:|
| os | 0.865 | 0.279 | 0.0683 | 0.0167 |
| os + baselines | 0.660 | 0.107 | 0.0206 | 0.0055 |
| os cfr+ | 0.775 | 0.322 | 0.1018 | 0.0324 |
| os cfr+ + baselines | 0.379 | 0.067 | 0.0190 | 0.0070 |
| os lcfr + baselines | 0.375 | 0.057 | 0.0183 | 0.0050 |
| es | 0.148 | 0.043 | 0.0124 | 0.0041 |
| es + baselines | 0.106 | 0.025 | 0.0072 | 0.0022 |
| es cfr+ | 0.198 | 0.065 | 0.0220 | 0.0066 |
| es cfr+ + baselines | 0.100 | 0.033 | 0.0109 | 0.0037 |

Baselines cut outcome sampling's exploitability 3x at 10^6 and 10^7, and
external sampling's about 1.8x. They also undo the damage CFR+ does to
sampled regrets, which Schmid et al. (2019) reported as the first working
MCCFR+: plain outcome sampling with CFR+ ends twice as exploitable as
without, and with baselines it is ahead of baselines alone until somewhere
between 10^6 and 10^7 iterations.
Linear weighting with baselines is best for outcome sampling throughout.
The learning rate barely matters: 0.1 and 0.5 land within 10% of each other
at 10^6.

![Leduc exploitability by nodes touched, with and without baselines](img/leduc-vr.svg)

```
$ cfr-solver compare -g leduc --algorithms es,vr-es,os,vr-os -n 100000 --csv docs/data/leduc-vr.csv --svg docs/img/leduc-vr.svg
```

By nodes touched the gain holds: at 3.9x10^8 nodes, 0.0109 to 0.0033 for
outcome sampling and 0.0053 to 0.0027 for external sampling. A baselined node
costs more: 9.3 s against 5.5 s for external sampling and 13.9 s against
11.0 s for outcome sampling over the same budget. Given 9.3 s, plain
external sampling would touch about 6.6x10^8 nodes, and the slope of its
last decade (exploitability falling as nodes^-0.55) puts it near 0.0039, so
in wall time the baselines still win by about 1.4x.

On Liar's dice (one six-sided die each, wild ones) the gain is small: 0.156
to 0.128 for outcome sampling and 0.0069 to 0.0065 for external sampling at
10^6 iterations, 3 seeds. The only chance node is the roll at the root,
and that is most of the answer: an infoset's regret increment depends on
which of its histories the roll picked, and a baseline only corrects values
below a sampled outcome, never that choice (three-player Kuhn, which has the
same shape, shows it in numbers under "Baselines with three players").

### What the eager order estimates

The eager order is biased, but the bias has a closed form. Take a node where
outcome c is sampled with probability s(c) (the chance or opponent
probability, or the exploration policy q at the traverser's own node in
outcome sampling), stored baselines b(c), true child values v(c) and a
constant rate r. Updating b(a) before using it turns each sampled outcome's
corrected value into, in expectation,

```
E[x(c)] = b(c) + (1 - r + r s(c)) (v(c) - b(c))
```

instead of `v(c)`. So eager is a shrinkage estimator: it pulls every child
value toward its baseline by the factor `r (1 - s(c))`, more for rare
outcomes, and the variance falls with it. The test `eager es matches the
shrunk expectation` (and the outcome-sampling twin) builds that expectation
exactly over Leduc's tree, from the same stored baselines the sampler holds,
and checks 4,000 (es) or 20,000 (os) sampled regret increments against it:
every slot lands within five standard errors, while the same samples miss the
unbiased expectation. The phantom sampler differs in one detail: it takes the
baseline expectation `sum_c sigma(c) b(c)` before the update, so its shrink
factor is `1 - r` for every outcome. A scratch build that recomputes the
expectation after the update (the generic sampler's way) got 0.0073, 0.00052
and 5.1e-5 on 2x3-3 at 10^4, 10^5 and 10^6 iterations (6 seeds), between
eager and late early on and ahead of both at 10^6, so that detail is not what
makes eager work.

The trade is lower variance for a bias proportional to `v - b`, and `v - b`
is large while the baselines are young. That predicts a crossover, and both
games show one. Mean exploitability, 8 seeds on Leduc with outcome sampling
and plain regret matching, rate 0.5:

| | 10^3 | 10^4 | 10^5 | 10^6 | 10^7 |
|---|---:|---:|---:|---:|---:|
| no baseline | 1.967 | 0.828 | 0.267 | 0.0629 | 0.0175 |
| late | 1.846 | 0.621 | 0.106 | 0.0190 | 0.0054 |
| eager | 1.690 | 0.594 | 0.112 | 0.0279 | 0.0081 |
| late, running mean | 1.884 | 0.592 | 0.098 | 0.0211 | 0.0059 |
| eager, running mean | 1.806 | 0.562 | 0.091 | 0.0210 | 0.0059 |

and on phantom 2x3-3 (6 seeds, regret matching+ with linear averaging,
history baselines with rate 0.5):

| | 10^3 | 10^4 | 10^5 | 10^6 |
|---|---:|---:|---:|---:|
| late | 0.169 | 0.0305 | 0.00143 | 7.0e-5 |
| eager | 0.159 | 0.0044 | 0.00018 | 7.2e-5 |

On Leduc eager leads until about 10^4 iterations and loses from 10^5 on. On
2x3-3 it is 7x and 8x ahead at 10^4 and 10^5, and the two meet at 10^6, with
the share of history lookups that find no baseline down from 9% to 0.3%.
Full 3x3 has about 12 million infoset-history pairs, so 10^7 iterations is
still the early regime, which is where the README's phantom tables were
measured. The rate does not move the Leduc result: at 10^7, late sits between
0.0050 and 0.0057 and eager between 0.0074 and 0.0087 for every rate from
0.05 to 1. Regret matching+ does not flip it either (10^6 iterations: late
0.0189, eager 0.0215 with CFR+; 0.0197 and 0.0268 with linear CFR).

`Mccfr.Mean` makes the rate 1/k on a slot's k-th update, so the baseline is
the plain mean of every value it has seen and the eager shrink factor
`(1 - s(c)) / k` dies out: biased early, when shrinking pays, unbiased in the
limit. On Leduc it is the best baseline from 10^3 to 10^5 and ties late
running-mean at 10^7; with external sampling at 3x10^6 iterations (8 seeds)
eager running-mean gets 0.00439 against 0.00461 for late and 0.00513 for
eager at rate 0.5. A stale mean is a worse control variate than a recent
average once the strategy settles (late running-mean 0.0059 against 0.0054
for late at rate 0.5), so `Rate` stays the default for the late order.

## Public outcome sampling

Outcome sampling follows one history per iteration. Public outcome sampling
(POS) follows one public trajectory and carries every history consistent with
it: at each public state it samples one successor public state and evaluates
every private deal below it at once. Schmid et al. (2019) ran VR-MCCFR this
way without naming it; Davis, Schmid and Bowling (2020) wrote it down in
their Appendix E and proved that with predictive baselines it gives
zero-variance values. `Pos.Make` takes a game plus
`public : history -> string`, the public observation (Kuhn, Leduc and Liar's
dice export one). `create` builds the public tree once (Leduc: 1,939
histories in 242 public states) and rejects a key under which one infoset
lands in two public states, since that key would be leaking private
information.

At a public state S whose successor S' was sampled with probability q, every
history h in S and every action a get

```
u(h,a) = b(h,a) + 1[S(ha) = S'] (u(ha) - b(h,a)) / q
u(h)   = sum_a sigma(h,a) u(h,a)
```

and an infoset's regret is the sum over its histories of the opponent and
chance reach times `u(h,a) - u(h)`, divided by the probability of having
sampled S. The deal is private, so it has a single public successor and is
enumerated for free; Leduc's board card is public and gets sampled like an
action. Both players update in the same pass. Every public state owns its
buffers (reaches, values, predicted values), so a pass allocates nothing and
the cost is one sweep over each visited state's histories.

Predictive baselines: once an infoset's regrets have changed, regret matching
runs again, and every history sends up a second value, its estimate under
the next strategy. That value becomes the baseline of the edge it came
through; edges that were not sampled keep theirs, and nothing below them
changed. Theorem 3 of the paper says that once every terminal public state
below h has been sampled, `b(h,a)` is the exact value `u(ha | sigma^t)` and the
estimate of `u(h)` has zero variance. The tests check it at the root: after
`sweep` (one full-width pass, one of the paper's suggested starts) or after
plain sampling has visited every public state (`covered`), the root estimate
equals the exact value of the current strategy, from a separate reference
evaluator, within 1e-9 on each of the next 200 iterations (50 on Liar's dice). That
holds on Kuhn,
on Leduc with plain regret matching, CFR+ and DCFR discounts, and on
four-sided Liar's dice. Learned baselines on the same run miss by more than
1e-3, and a deliberately broken build that predicts with the current strategy
instead of the next one fails six tests. Discounting does not break the
prediction because regret matching reads only the positive regrets,
normalized, and DCFR scales all of those by the same factor.

Leduc, regret matching+ with linear averaging, uniform public sampling, mean
of 4 seeds:

| iterations | 10^4 | 10^5 | 10^6 |
|---|---:|---:|---:|
| no baseline | 0.862 | 0.256 | 0.0757 |
| learned (rate 0.5) | 0.245 | 0.00726 | 0.000966 |
| predictive | 0.157 | 0.00655 | 0.000981 |
| predictive, sweep first | 0.0472 | 0.00804 | 0.00156 |

One POS iteration touches about 53 histories against 16 for outcome
sampling, so the chart puts them on nodes touched (`os` and `vr-os` ran four
times as many iterations). At 5.3x10^7 nodes predictive POS is at 0.00098;
outcome sampling with learned baselines is at 0.0102 after 6.2x10^7 nodes and
without them at 0.0525. In CPU time over the 4 seeds that was 15.5 s for
predictive POS and 29.9 s for `vr-os`.

![Leduc exploitability by nodes touched, POS against outcome sampling](img/pos-leduc.svg)

```
$ cfr-solver pos --game leduc --variants plain,learned,predictive,predictive/sweep,os,vr-os --iterations 1000000 --seeds 4 --per-decade 2 --samples 200 --csv docs/data/pos-leduc.csv --svg docs/img/pos-leduc.svg --variance-svg docs/img/pos-variance.svg
```

The second chart is the paper's Figure 2b measured at the root: the mean
squared error of the root estimate over 200 independent passes from the same
solver state, against the exact value. Without a baseline it stays between
12 and 145. Learned baselines bring it down to 6x10^-6 by 10^6 iterations.
Predictive baselines hit exactly zero (which the log axis cannot show, so
the line stops): at 3,162 iterations the least covered seed had seen 240 of
the 242 public states and the error was 3.6x10^-9, and from 10^4 on it is 0.
The sweep variant is zero from the first pass on, so it has no line.

![Mean squared error of the root value estimate](img/pos-variance.svg)

The sweep wins early (0.047 against 0.157 at 10^4) and loses later. With 8
seeds at 10^6 it is 0.00165 against 0.00102, so that is not noise. A sweep
in front of plain or learned POS changes nothing (0.0757 and 0.00101 at
10^6), so it is something about predictive baselines that start out exact,
and I don't have an explanation yet.

### Sampling public states on policy

The paper samples public successors uniformly. That is fine in Leduc, where
a public state has two or three successors, and bad in Liar's dice, where
every bid is public: with one six-sided die each there are 12 bids, so up to
12 successors per state, the importance weights are products of those
counts, and uniform POS does worse than plain outcome sampling.
`?epsilon` (`/on:E` on the command line) samples a successor with the
reach-weighted probability of getting there instead, mixed with uniform at
rate E:

```
q(S') = E / |T(S)| + (1 - E) sum_{h in S, a: S(ha) = S'} pi(h) sigma(h,a) / sum_{h in S} pi(h)
```

where `pi(h)` is the full reach (both players and chance). Any q with full
support keeps the estimate unbiased (the exact-increment test passes with
E = 0.3), and Theorem 3 still holds once everything is covered (the root
check passes too). On Leduc it does not matter: at 10^6 iterations, 0.00108
with E = 0.5 against 0.00110 uniform (4 seeds).

Liar's dice (one six-sided die each, wild ones), regret matching+ with
linear averaging, 2 seeds, 10^5 POS iterations and 1.6x10^6 for outcome
sampling, about 1.6x10^7 nodes each:

| | exploitability | public states covered |
|---|---:|---:|
| POS predictive, uniform | 0.513 | 3,912 of 8,192 |
| POS no baseline, E = 0.1 | 0.220 | 4,229 |
| POS learned, E = 0.1 | 0.214 | 4,936 |
| POS predictive, E = 0.1 | 0.141 | 4,626 |
| outcome sampling | 0.136 | |
| outcome sampling, learned baselines | 0.080 | |

Sampling on policy is worth 3.6x here, and predictive is the best POS
baseline, but per node POS loses to outcome sampling on this game. All of
Liar's dice's chance is the private roll at the root, so the 36 rolls POS
carries through every public state are the same 36 everywhere, and fewer
than two thirds of the public states have been seen after 10^5 iterations,
so Theorem 3 never gets to apply. Leduc has a public card in the middle and
242 public states, which is the shape POS is built for. (The CPU times in
this run, 25 s against 335 s, are not a fair comparison: CFR+ discounts the
whole regret table every iteration and outcome sampling ran 16x as many.)

![Liar's dice exploitability by nodes touched](img/pos-liars.svg)

```
$ cfr-solver pos --game liars --variants "uniform=predictive,predictive=predictive/on:0.1,learned=learned/on:0.1,plain=plain/on:0.1,os,vr-os" --iterations 100000 --os-scale 16 --seeds 2 --per-decade 2 --csv docs/data/pos-liars.csv --svg docs/img/pos-liars.svg
```

### Predictive baselines in the generic samplers

`Mccfr.Predictive` is a third baseline next to `Rate` and `Mean`, for both
samplers (`pvr-es` and `pvr-os` in `compare`). The walk returns the predicted
value through a mutable field, and the sampled edge's baseline becomes the
child's predicted value. At the traverser's own nodes the prediction
reweights with regret matching on the updated regrets; at opponent nodes the
current strategy stands in, because the opponent's regrets do not move in
this pass. It is always the late order (`create` rejects eager). The
exact-increment test passes on Leduc for both samplers. On Leduc it is a
wash, 4 seeds, plain regret matching, by nodes touched:

| nodes | 10^7 | 10^8 | 3.9x10^8 |
|---|---:|---:|---:|
| os, learned | 0.0301 | 0.0082 | 0.0033 |
| os, predictive | 0.0312 | 0.0063 | 0.0036 |
| es, learned | 0.0188 | 0.0058 | 0.0028 |
| es, predictive | 0.0189 | 0.0059 | 0.0030 |

and a predictive node costs 20% to 30% more CPU (seed 1: 15.9 s against
13.3 s for outcome sampling, 11.8 s against 9.0 s for external sampling). Davis et al. found the same
ordering in their Figure 1: the big gap is between baselines that weight
histories by the current strategy and the infoset baseline, not between
predictive and learned history baselines. POS is where predictive baselines
pay, because there the theorem applies.

---

[All write-ups](README.md) · Next: [Deep CFR](deep-cfr.md)
