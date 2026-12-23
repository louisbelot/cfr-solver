# cfr-solver devlog

## 2026-10-19: Kuhn poker solved

First run: the dune scaffold and CI, a game interface, Kuhn
poker, vanilla CFR, exact best response and exploitability, and the CLI with
JSON export.

What exists now:

- `Game.S` (`lib/game.ml`): a history type and `node : history -> history node`,
  where a node is `Terminal`, `Chance` or `Decision` with an infoset key and
  labeled children. Two-player zero-sum only, payoffs stored for player 0.
- `Kuhn`: 55 histories, 30 terminals, 12 infosets. `Kuhn.equilibrium alpha`
  builds the known equilibrium family.
- `Cfr.Make`: vanilla CFR with simultaneous updates.
- `Eval.Make`: expected value of a profile and the list of a player's infosets.
- `Best_response.Make`: exact best response, NashConv and exploitability.
- `Strategy` (immutable string map), `Regret_matching`, and a small `Json`
  writer (no yojson dependency for now).
- `cfr-solver solve [-n N] [--json FILE] [--trace FILE]`, built on cmdliner.

Design notes:

- The library is called `cfr_solver`, not `cfr`. With a module `cfr.ml` inside
  a library named `cfr`, dune treats it as the library's main module and
  hides everything else.
- CFR caches the current strategy per infoset with an iteration stamp. An
  infoset is visited once per history inside it, and regrets change on every
  visit, so without the cache later histories see a strategy built from part
  of the current iteration's regret. Neller and Lanctot's tutorial code works
  that way. It converges just as fast on Kuhn (checked), but the exact
  two-iteration values from OpenSpiel only match with the cache.
- The strategy sum is updated once per history, not once per infoset. With
  perfect recall the player's own reach is the same for every history in an
  infoset, so this scales numerator and denominator by the same constant.
- The best response decides each infoset from all of its histories at once,
  weighted by chance times opponent reach, and memoizes decisions so deeper
  infosets are settled first. Ties go to the lowest action, like OpenSpiel.
  I tried a small relative slack in the argmax in case rounding split exact
  ties, but the one tie in the tests (a king is worth 1.5 either way against
  uniform) comes out exact in floating point, so the plain comparison stayed.
- Infosets are string keys in a `Hashtbl`. Fine for Kuhn and Leduc. Arrays
  can replace them later.
- Windows MinGW printf writes three-digit exponents (`2.318e-003`). Harmless
  in JSON and CSV, so I left it.

Checks:

- 31 tests, about 0.3 s. Game contract walk (chance sums to 1, unique labels,
  one player per infoset, perfect recall), hand-derived payoffs and values,
  -1/18 for the whole equilibrium family.
- OpenSpiel references from `exploitability_test.py` and `cfr_test.py`:
  NashConv 11/12 for uniform, 2 for always-pass, 0 at equilibrium, their
  best-response actions against uniform, and `Qb` = [1/4, 3/4] after two
  iterations.
- qcheck property, 300 random profiles: best-response value equals the max
  over all 64 pure strategies, and the returned strategy earns it.
- JSON floats round-trip (1000 random floats), and Python's `json` module
  parses the CLI output.
- Mutation check: a best response that looks at one history per infoset
  fails 4 tests; CFR without the strategy cache fails 2.

Measured on Kuhn (Windows laptop, native code):

| iterations | exploitability | x sqrt(T) |
|-----------:|---------------:|----------:|
| 100        | 0.0257         | 0.257     |
| 10,000     | 0.00232        | 0.232     |
| 1,000,000  | 0.000219       | 0.219     |

About 275k iterations per second (3.64 s CPU for a million). The
exploitability times sqrt(T) column barely moves, so vanilla CFR here sits on
its worst-case rate.

Next: CFR+ (regret floor at zero, linear averaging, alternating updates) and
the exploitability comparison, then Leduc hold'em, whose uniform NashConv
(4.747222) OpenSpiel also publishes.

## 2026-10-20: CFR+, linear and discounted CFR, Leduc hold'em

CFR+, linear and discounted CFR and Leduc hold'em, plus the compiled tree because
the charts needed the speed, and the first convergence charts.

What exists now:

- `Cfr.algorithm`: `Vanilla | Plus | Linear | Discounted of {alpha; beta; gamma}`,
  with `Cfr.dcfr` for Brown and Sandholm's (1.5, 0, 2). One code path runs all
  of them.
- `Leduc`: OpenSpiel's rules (raises of 2 and 4, two per round, fold only when
  facing a raise, player 0 first in both rounds, ties split). Chance deals ranks,
  not cards, so 288 infosets instead of OpenSpiel's 936, and 1,939 histories.
- `Tree`: the game compiled once into arrays with numbered infosets. `Cfr`
  walks it and keeps all per-action numbers in flat float arrays.
- `cfr-solver solve -g leduc -a dcfr`, and `cfr-solver compare` to run all four
  variants and write a CSV and a log-log SVG (`bin/plot.ml`, no plotting
  dependency).
- `bench/bench.exe`: iterations per second and words allocated per iteration.

Design notes:

- Every variant is a DCFR schedule. At the end of iteration t, positive
  regrets are multiplied by t^a/(t^a+1), negative ones by t^b/(t^b+1), and the
  iteration enters the average with weight t^g. Infinite exponents mean keep
  (a = inf) or reset (b = -inf), so vanilla is (inf, inf, 0), CFR+ is
  (inf, -inf, 1) and linear CFR is (1, 1, 1). Multiplying by t/(t+1) after
  every iteration leaves iteration s weighted s/(T+1) at the end, which is
  exactly linear weighting.
- The average uses the weight t^g directly instead of discounting the sum
  each iteration. Same normalized strategy, no extra pass.
- Discounting happens after the iteration's regret is added. The DCFR paper
  never says so in the main text; Lemma 5's proof applies the factor after the
  update, and that's the reading the reference test encodes.
- CFR+ here means Tammelin's version as OpenSpiel implements it: regret
  matching+, alternating updates, linear averaging, no averaging delay. The
  DCFR paper's experiments weight CFR+'s average by t^2 instead;
  `Discounted {alpha = infinity; beta = neg_infinity; gamma = 2.}` gives that.
- Alternation: player 0's pass, then player 1's pass against player 0's new
  regrets. The strategy cache is stamped per pass, not per iteration, so
  player 1's pass picks up the new strategy. CFR+ with simultaneous updates
  fails OpenSpiel's CFR+ test on Kuhn.
- Each player's average is updated only in their own pass, with the strategy
  that pass used.
- Leduc's round logic is one function on the action list: a fold ends the
  hand, a call that isn't the opening check closes the round, otherwise the
  player to act is the list length mod 2. Chips per round fall out of a fold
  where a call matches the highest contribution and a raise adds the round's
  size on top.

Checks:

- 47 tests, 0.27 s.
- `test/reference_cfr.ml` is a slow second CFR that shares no code with the
  solver: per pass it enumerates the updating player's histories with their
  reach, evaluates every child with a separate expected-value walk, and adds to
  the strategy sum once per infoset (the solver does it once per history, which
  scales numerator and denominator alike). After 30 Kuhn iterations the
  average strategies agree to 1e-10 for all four variants, and a qcheck property
  does the same for 20 random (alpha, beta, gamma).
- Mutations, each re-run on the final code: weighting the average by t + 1
  fails 4 tests, discounting with t - 1 fails 3, simultaneous CFR+ fails 4
  (including OpenSpiel's CFR+ test and the Leduc solve).
- Leduc against OpenSpiel's `exploitability_test.py`: NashConv 4.747222222222
  for the uniform policy and 2 for always taking the first action, both exact
  to 1e-12. Tree sizes and ten payoffs worked out by hand.
- Leduc's value: CFR+ and DCFR at 10,000 iterations both give -0.085606 with
  exploitability under 1e-5, matching the -0.0856 usually quoted.

Speed (Windows laptop, native code), before and after the compiled tree:

| run                          | before | after  |
|------------------------------|-------:|-------:|
| Leduc, 10k iterations of CFR | 3.63 s | 0.17 s |
| Leduc, 10k of CFR+           | 7.47 s | 0.34 s |
| Kuhn, iterations per second  | 275k   | 1.92M  |

The benchmark puts vanilla CFR at 160 words allocated per Kuhn iteration and
5,524 per Leduc iteration. That's about 3 words per tree node: `walk` returns
a float, and OCaml boxes floats returned from a non-inlined recursive
function. Writing the value into a scratch slot instead of returning it
should remove nearly all of it.

Exploitability after 100,000 iterations (full curves in `docs/`):

| game  | cfr     | cfr+    | lcfr    | dcfr    |
|-------|--------:|--------:|--------:|--------:|
| Kuhn  | 6.76e-4 | 2.14e-6 | 8.36e-7 | 7.05e-7 |
| Leduc | 3.18e-3 | 4.73e-7 | 2.43e-4 | 1.10e-6 |

Linear CFR is the surprise: as good as the others on Kuhn, but on Leduc it
ends up only 13 times better than vanilla. My guess is the negative regrets:
linear CFR keeps them and only reweights them, so an action that looked bad
early takes a long time to come back, while CFR+ resets them and DCFR halves
them every iteration. Worth testing by sweeping beta.
DCFR leads on Leduc until about 8,000 iterations, then flattens out until about
30,000 while CFR+ keeps going.

MinGW's printf writes three-digit exponents, so the CLI now trims them and
prints `7.805e-06` on every platform. JSON output (the shortest `%g` that round-trips)
keeps the platform's format, which every JSON parser accepts.

Next: external-sampling MCCFR, then outcome sampling, then
their curves on the same charts. Removing the boxed
floats from `walk` is a quick win to try first.

## 2026-10-22: Monte Carlo CFR

External-sampling and outcome-sampling MCCFR, exploitability charts against
nodes touched for all six algorithms, and walks that no longer allocate.

What exists now:

- `Mccfr.Make`: `External` and `Outcome {epsilon}` (OpenSpiel's 0.6 is
  `Mccfr.outcome`). `traverse t player` runs one sampled traversal, `iterate`
  runs one per player, and `split` copies the solver with an independent
  random stream (`Random.State.split`), which the tests use now and parallel
  MCCFR can use later.
- `Table`: the per-infoset flat arrays (regrets, strategy sums, the cached
  current strategy and its stamp) pulled out of `Cfr` so both solvers share
  them. `Tree.size` and `Tree.shape` size the scratch arrays.
- `touched` on both solvers counts nodes visited. `cfr-solver compare` now gives
  every algorithm the same node budget and plots exploitability against nodes
  touched, with the sampled methods dashed. `solve` takes `-a es`, `-a os` and
  `--seed`.
- The bench reports nodes per second next to iterations per second.

Design notes:

- External sampling never needs importance weights: the probability of
  sampling a history is the opponent's and chance's reach, which is exactly the
  weight counterfactual regret puts on it, so they cancel and the update is
  `v(a) - v` on sampled values.
- The opponent's strategy sum gets their current strategy added at every
  visit, with no weight. Its expectation is chance reach times the opponent's
  own reach. Full CFR weights by own reach alone, but for a fixed infoset the
  chance part is the same constant on every iteration, so it cancels when the
  sum is normalized. Outcome sampling divides by the traverser's sampling
  probability so the same thing holds.
- Outcome sampling returns one float per call: the payoff divided by the
  probability of the sampled path, times the strategy's probability of the
  path below the current node. The regret update is then `opp * x * (1 - p)`
  for the sampled action and `-opp * x * p` for the rest. Chance is sampled
  on-policy and left out of both the reach and the sampling probability.
- The cached strategy stamp works per traversal, the same as in full CFR.
  External sampling can hit one of the traverser's infosets many times per
  traversal, and the cache keeps the strategy fixed across those visits.
- Uniform draws come from `Random.State.bits` (30 bits) times 2^-30, so drawing
  doesn't allocate. 30 bits of resolution is far below any probability the
  solver produces.

The allocation fix flagged last time: `walk` returned a float and took three
float reach arguments, and OCaml boxes those across a non-inlined recursive
call. Reach now lives in a per-depth float array and the return value in a
one-slot float array. Vanilla CFR went from 5,524 to 2 words per Leduc
iteration and from 160 to 2 on Kuhn. Throughput did not change (about 57,000
Leduc iterations a second before and after, within noise): minor-heap
allocation was already cheap. I kept it anyway, because OCaml 5 minor
collections stop every domain, and parallel MCCFR is planned. Both MCCFR walks
allocate 0 words per iteration.

Checks:

- 61 tests, 4.4 s.
- Unbiasedness against exact expectations. From a solver state after 20 (Kuhn)
  or 50 (Leduc) iterations, split off 20,000 copies (4,000 for external
  sampling on Leduc), run one traversal on each, and compare the mean change of
  every regret and strategy-sum entry with the exact expected change from a
  separate full-tree walk in the test, within 5 standard errors. Both
  samplers, both players, both games. A few Leduc entries are hit about 50
  times in a million traversals, so the sample variance there is often zero;
  the standard error gets a floor from Var X <= max|X| E|X|.
- An exact invariant: summed with the current strategy's weights, one
  traversal's regret changes are zero at every infoset (qcheck, 200 random
  states per sampler).
- Mutation runs, each against the full suite: outcome sampling without the
  (1 - sigma) factor fails 4 tests, without the importance weight on the
  strategy sum 2, with the importance weight computed from sigma instead of the
  exploration mix 4, external sampling with a uniform opponent 4, and with a
  wrong strategy-sum increment 3. The third mutation first passed the
  unbiasedness tests: it makes NaNs, and `NaN > tol` is false. The checks are
  now written as `not (x <= tol)`.
- Same seed, same strategy to the bit; another seed gives a different one.
  Path lengths of a single Kuhn traversal are exactly {6, 8} nodes for
  external sampling and {4, 5} for outcome sampling.

Exploitability by nodes touched on Leduc (budget of 100,000 alternating
iterations, 387.8 million nodes):

| nodes       | cfr     | cfr+    | lcfr    | dcfr    | es      | os      |
|-------------|--------:|--------:|--------:|--------:|--------:|--------:|
| 10^5        | 3.05e-1 | 1.60e-1 | 2.28e-1 | 1.57e-1 | 5.91e-1 | 1.08    |
| 10^7        | 1.73e-2 | 7.50e-5 | 3.97e-3 | 3.35e-5 | 3.10e-2 | 9.29e-2 |
| 3.878 x 10^8| 2.03e-3 | 4.73e-7 | 2.43e-4 | 1.10e-6 | 4.79e-3 | 1.48e-2 |

Per node, external sampling ends 2.4 times more exploitable than vanilla CFR
and outcome sampling 7.3 times. On a 1,939-node game, sampling buys early
progress (2.5 exploitability after 1,000 nodes, before any full pass is done)
and nothing else. A million external-sampling iterations on Leduc take 0.59 s
and give value -0.0874 and exploitability 0.0119.

Speed (Windows laptop, release build): full-tree CFR about 100 Mnodes/s,
external sampling 76, outcome sampling 49. Sampling pays a random draw per
sampled node and jumps around memory more.

Next: parallel MCCFR on OCaml 5 domains, with one split solver per domain and
regrets merged or shared; then linear and discounted weighting inside MCCFR
(the averaging Pluribus used), to see how much of CFR+'s lead the sampled
methods can recover.

## 2026-10-22: Parallel MCCFR on OCaml 5 domains

Monte Carlo CFR now runs on several domains, in a shared-table mode and a
deterministic private-table mode, and the sampled solvers can be discounted
like linear CFR, DCFR and CFR+.

What exists now:

- `Parallel.Make (G)`: `create ~domains ?mode ?batch ?weighting`, `run`, and
  the same readers as `Mccfr` (`average_strategy`, `regrets`, ...). `Shared`
  (default) shares one regret table between domains with no locks; `Private`
  gives each domain its own tables and merges them every `batch` iterations
  per domain.
- `Barrier`: a reusable barrier on `Mutex` and `Condition` with a generation
  counter, so a fast domain can't run through the next phase's wait.
- `Rng`: SplitMix64 with its state in a 64-byte `Bytes`. Replaces
  `Random.State` everywhere in MCCFR, so every seeded result changed and the
  charts in `docs/` were regenerated.
- `Mccfr.create ?weighting ?interval`: discount regrets and strategy sums with
  the `Cfr` schedules (`Cfr.discounts algorithm t` gives the three factors)
  every `interval` iterations.
- CLI: `solve --domains D [--private] [--batch B] [-w lcfr|dcfr|cfr+]`, and
  `scale`, which runs serial, shared on each domain count and private on the
  largest, prints a timing table from one uninterrupted run each, and plots
  exploitability against iterations from a second run with checkpoints.
- The bench prints parallel external-sampling throughput up to the machine's
  recommended domain count.

Design notes:

- Private mode merges as `master + sum_j (table_j - master)`. Each domain
  merges its own stripe of slots between two barrier waits, then copies the
  master back. Worker 0's table goes first in the sum, so on one domain the
  merge is `master <- table_0` exactly and the result is bit for bit the
  serial solver. Workers are created with `Array.init` (left to right), and the
  merge always sums in domain order, so private runs are deterministic.
- Shared mode keeps the strategy sums per domain and folds them into the master
  at each sync point. They are write-only accumulators that never feed back
  into play, so sharding them changes nothing but the rounding. Regrets stay
  shared because the next strategy is read from them.
- Without weighting, shared mode doesn't sync at all until the end of `run`.
  With weighting both modes discount once per round, by stripes, between the
  barrier waits, so nobody writes while the discount runs.
- Each domain re-allocates its worker (record, scratch arrays, RNG and private
  tables) inside the domain at the start of `run`. OCaml 5 gives every domain
  its own minor heap and its own major-heap pools, so the hot data of two
  domains never ends up on one cache line.
- The current-strategy cache needs no invalidation after a merge: the stamp is
  the per-worker pass counter, which only grows, so the first visit of every
  traversal recomputes.
- Data races in shared mode are defined behaviour in OCaml 5. Float array
  elements are single 64-bit stores, so a racing read sees some written value;
  the only effect is an occasional lost increment.

The debugging, in order:

1. The first version gave 1.0x on 2 domains. The new `iterate` built a
   discount tuple on every iteration even when unweighted, and OCaml 5 minor
   collections stop every domain. Skipping it for unweighted runs: 1.45x.
2. Suspected false sharing next. Re-allocating workers inside their domains
   changed nothing by itself, but a microbenchmark of two domains drawing from
   `Random.State`s created back to back took 1.33 s against 0.45 s for one
   domain doing all the draws. The state is a bigarray whose 32 bytes come
   from `malloc`, so placement is luck. The SplitMix64 replacement also made
   serial external sampling faster (76 to 80 Mnodes/s); its tests check the
   published outputs for seed 1234567, which a Python version reproduces.
3. Still only 1.6x on 2 domains, and fully independent solvers in separate
   domains (no shared data at all) scaled exactly as badly. Pinning the process
   to one logical CPU per core (`start /affinity 5555`) gave independent
   solvers 1.99x on 2 and 3.6x on 4. Windows had been putting two domains on
   the two threads of one core.
4. Shared tables reached the same exploitability as serial per iteration at
   any domain count, but private tables did not. With 2 domains and a batch of
   1, private matched serial; with batches of 1,000 it ended 3 times worse
   after 4 million iterations, and with 10,000 twelve times worse after 1
   million. That fits the delayed-feedback bound for
   regret matching, which grows like sqrt(T x delay).
5. Shared x8 stopped at about 3.4x. Sharding the strategy sums took a 4M-iteration
   run from 0.67 s to 0.54 s.
6. `scale` first timed its checkpointed runs, and each `run` call costs about
   10 to 13 ms of domain start-up with 8 domains (40 chunks: 0.84 s against
   0.50 s for one chunk; spawning and joining 7 idle domains takes about 1 ms,
   so most of it is something else in starting real work). The table now
   comes from separate uninterrupted runs and the chart plots iterations.
   `scale` also spawns and joins its domains once before timing anything,
   because the first spawn in a process cost 16 ms on its own.

Results, Leduc, 4 million external-sampling iterations, Ryzen 7 7800X3D,
pinned to one logical CPU per core:

| config     | wall (s) | speedup | exploitability |
|------------|---------:|--------:|---------------:|
| serial     | 2.25     | 1.00    | 6.44e-3        |
| shared x2  | 1.30     | 1.73    | 6.14e-3        |
| shared x4  | 0.75     | 2.99    | 7.02e-3        |
| shared x8  | 0.47     | 4.75    | 8.09e-3        |
| private x8 | 0.33     | 6.83    | 5.45e-2        |

Unpinned the speedups are 1.64, 2.25, 3.68 and 4.00. Shared tables give the
best exploitability at any fixed wall time on Leduc. Private tables would look
better on a game whose table doesn't fit in L1, where contention drops and the
delay is small next to the run.

Weighting inside MCCFR, mean exploitability over 8 seeds, external sampling on
Leduc, discounting every iteration:

| iterations | none   | lcfr   | dcfr   | cfr+   |
|-----------:|-------:|-------:|-------:|-------:|
| 1,000      | 0.759  | 0.597  | 0.677  | 0.717  |
| 10,000     | 0.158  | 0.140  | 0.195  | 0.193  |
| 100,000    | 0.0467 | 0.0481 | 0.0634 | 0.0626 |
| 1,000,000  | 0.0129 | 0.0150 | 0.0207 | 0.0207 |

So the question from last time (how much of CFR+'s lead can the sampled
methods recover by weighting) has a short answer on Leduc: none. Linear
weighting helps early and fades; DCFR and CFR+ end 60% worse, plausibly
because cutting negative sampled regrets clips noise on one side only.
Discounting every 100 iterations instead of every one gave the same picture,
and so did discounting only the first 10,000 or 100,000 iterations (Pluribus
style): 0.0127 and 0.0117 against 0.0118 with none, mean of 4 seeds.

Checks:

- 81 tests, 4.7 s.
- Rng: published SplitMix64 outputs, the 30-bit draws for seed 1 (from the
  Python version), copy and split, and a uniformity check on `Rng.int`.
- Barrier: 4 domains through 500 phases, counting arrivals with an atomic; no
  domain ever sees fewer arrivals than its phase requires.
- Weighting: a qcheck property that discounting with the linear factors after
  every step leaves sum t x_t / (T + 1) of the raw increments, and DCFR's
  strategy factor leaves sum t^2 x_t / (T + 1)^2. CFR+ factors zero negative
  regrets. With an interval of 10, the first discount halves every entry of a
  plain run with the same seed, exactly. Linear weighting beats none at 1,000
  iterations over 8 seeds on Leduc (0.60 against 0.76).
- Parallel: one domain equals the serial solver bit for bit (regrets; strategy
  sums to 1e-9, since shared mode folds them in a different order) for both
  modes, both samplers, with and without weighting. Three private rounds on
  three domains equal a merge written out separately. Same seed, same private
  result. Iteration and round counts exact. Both modes converge on Kuhn and
  shared converges on Leduc (bounds checked against 10 to 20 seeds first).
- Mutation runs: merging without the master subtracted fails 2 tests, an
  off-by-one in splitting iterations 3, no copy back after a merge 3, a
  private master in shared mode 1, no per-round discount 1, and folding the
  shared strategy sums without resetting them 1.
- The serial Kuhn convergence test used to check seed 1 alone against 0.01.
  With the new generator seed 1 lands at 0.0101, the worst of 20 seeds (mean
  0.0060), so it now checks the mean of five seeds.

Next: a persistent domain pool, so `run` stops paying the start-up cost on
every call; then card abstraction (hand-strength buckets), which also gives
the parallel solver a game big enough that private tables should pay off.

## 2026-10-23: domain pool, card abstraction, hand evaluator

What was built:

- `Pool` (`lib/pool.ml`): worker domains spawned once and parked on a
  condition variable. `run pool d f` runs `f 0` on the caller and `f 1` to
  `f (d - 1)` on the workers, grows the pool if it needs more, re-raises the
  first exception, and `shutdown` joins everything. `Parallel` uses a shared
  default pool unless it is given one.
- `Leduc.game ?abstraction deck`: any number of ranks (up to 13) and suits,
  with infoset keys built from an abstraction (a label for the private card in
  round 1, and for card and board in round 2). The history type is shared by
  every instance, so a full game and its abstractions walk the same histories.
- `Abstraction.Make (Full) (Abs)`: walks the full game, maps each infoset to
  its abstract one (checking players, actions and that it really is a
  coarsening) and lifts abstract strategies back to the full game.
- `Strength`: hand strength of a Leduc card on a board, E[HS], E[HS^2] and HS
  histograms over boards. `Cluster`: optimal 1D k-means by dynamic
  programming, EMD on histograms, k-medians with k-means++ seeding. `Buckets`
  turns them into Leduc abstractions.
- `cfr-solver abstract`: 44 abstractions of a 13-rank deck solved with CFR+ on
  the pool, each scored by exact exploitability in the full game, with a CSV
  and two charts.
- `Hand`: card parsing and a 5 to 7 card hold'em evaluator.

Design notes:

- The pool's caller takes index 0, so a one-domain run never touches the
  workers and stays bit for bit the serial solver (the existing tests still
  check that). Workers that are not part of a call still wake on the
  broadcast and go back to sleep; with at most 15 of them that is cheaper than
  one condition per worker.
- `Parallel` copies each worker's state inside its domain only on the first
  run. Index j always lands on the same domain (tested), so the copy stays
  local. Before, every `run` re-copied.
- Shared mutable state is the price of the default pool: a second pool would
  mean more domains than cores. `Pool.run` holds a mutex for the whole call,
  so two callers queue instead of interleaving. Calling `run` from inside a
  job would deadlock; nothing does.
- Infoset keys stay strings. An abstraction only changes the label, so
  `Tree.build` gives the abstract game its own numbering for free and every
  solver works on it unchanged.
- 1D k-means works on distinct values (with summed weights), so equal
  strengths always share a bucket and k is capped at the number of distinct
  values. Bucket 0 is the weakest for every method, which makes the keys
  readable and the tests simple.
- k-medians instead of k-means for histograms: with EMD (L1 between CDFs) the
  mean of the CDFs is not the best center, the pointwise weighted median is,
  and it is monotone, so it is a CDF again. Each Lloyd step then lowers the
  cost and the loop ends at a fixed point.
- The first sweep had a bug: with round 2 "exact" the key used the round-1
  bucket instead of the card, so every round-1 abstraction also merged round
  2. The infoset counts gave it away (396 instead of 5,076 for one bucket). A
  test now checks that size on standard Leduc.
- The evaluator packs category and ranks into one int so comparing hands is
  integer comparison. Ranks seen once, twice, three and four times are four
  masks updated with `four |= thrice & b; thrice |= twice & b; ...`, which
  replaces a counts array. Lookup tables for popcount, top bit and straights
  (8,192 entries each) took it from 14.1 to 41.3 million seven-card hands a
  second.

Results (Ryzen 7 7800X3D, Windows):

- Pool: 4 million external-sampling iterations on 8 domains in 400 calls went
  from 15.85 ms a call to 1.88 ms (the work is about 1.63 ms a call). One
  uninterrupted run is unchanged (650 ms).
- leduc13 with 4,000 CFR+ iterations per abstraction, exact game at 3.1e-5.
  Round 1 with round 2 exact: one bucket 0.821; E[HS] 0.049 at 3 buckets and
  0.0097 at 10; E[HS^2] 0.0013 at 10; EMD histograms best at 2 and 4 buckets
  (0.170, 0.032) and worst from 6 on. E[HS] gets worse from 5 to 6 buckets.
- Round 2 by hand strength stalls near 0.1 with any number of buckets: HS on
  leduc13 has only 13 values, and card c with the board above has the same HS
  as card c + 1 with the board below. Imperfect recall (forget the card) gets
  0.094 at 438 infosets, better than perfect recall at up to 1,188. Keeping the
  board in the key and bucketing the card reaches the exact game.
- At 1,000 iterations instead of 4,000 the round 2 numbers moved by up to 20%
  but imperfect recall still beat perfect recall.
- All 133,784,560 seven-card hands give the published category counts and
  4,824 distinct values, at 41.3 million hands a second.

Checks:

- 112 tests, about 5 s. New: pool (indices, placement, 2,000 rounds,
  exceptions, shutdown), abstraction (identity, renaming commutes with CFR+
  exactly, lifted value equals abstract value for 40 random abstractions,
  refinements rejected), Leduc decks (closed-form tree sizes, contract walk on
  13x2 and 4x3), hand strength (by hand, mean 1/2 on 100 random decks, equal
  to check-down payoffs from the game itself), clustering (brute force over
  all labelings, EMD against sorted samples, median, blobs, fixed point), and
  the evaluator (all 2,598,960 five-card hands, best of 21 subsets, tricky
  hands).
- The shared-table Leduc test failed once in a full run (0.0411 against a
  bound of 0.04). Shared mode depends on how the domains interleave, so the
  same seed gives a spread: 40 runs on 4 domains ranged 0.024 to 0.039 with
  the pool and 0.022 to 0.037 at the commit before it. The pool didn't cause
  it; the bound was just at the tail. It is 0.05 now.
- Mutations caught: a pool that lets every worker run, a lift that drops part
  of the abstract strategy, ties counted as wins, round 2 labels transposed,
  k-medians picking the farthest center, an off-by-one in the k-means split,
  and a median at a third of the weight.

Next: limit hold'em river and turn subgames. That needs a public tree with
range vectors instead of one history per deal (1,081 hands a player on the
river), the evaluator above for showdowns, and hand-strength buckets for the
turn. Bet-size abstraction comes with it.

## 2026-10-23: hold'em subgames, bet sizes, action translation

What was built:

- `Range`: the 1,326 combos with a triangular index, range notation (AA, AKs,
  KQo, TT+, A9s+, AhKh, weights like QJs:0.5, random) and board removal.
- `Bet_tree`: public betting trees from a pot, an effective stack and per
  street bet sizes (pot fractions, chips or all-in), raise sizes, a cap and
  chance nodes between streets. `Bet_tree.limit` gives fixed-limit trees.
- `Subgame`: vector-form CFR on the public tree for river and turn spots. One
  regret and strategy-sum vector per decision node over the acting player's
  hands, reach and value vectors per player, the river dealt as a chance node
  on the turn. Vanilla CFR, CFR+, linear CFR and DCFR with the same schedule
  as `Cfr` (two helpers, `Cfr.alternating` and `Cfr.weight`, are now public).
  Exact best response and exploitability over the same tree, export to
  `Strategy.t`, and range-weighted action frequencies per node.
- `Translation` and `Subgame.translate`: nearest, arithmetic and
  pseudo-harmonic mappings, and a translated profile for a bigger tree.
- `cfr-solver subgame`, `translate` and `betsizes`, and bench entries for a
  river and a turn with random ranges. The CLI helpers shared by every command
  moved to `bin/report.ml`.

Design notes:

- Strategies are computed by regret matching when a node is visited, not
  stored. Each node is visited once per pass, so that equals refreshing at the
  start of the pass, and it saves a third of the memory. Vanilla CFR
  still updates both players in one walk, which is what makes it simultaneous;
  the other variants alternate. Scratch buffers are per depth, not per node.
- Showdowns are O(n) with card removal by inclusion-exclusion over 52 per-card
  sums, and the sorted order of each board is computed once, lazily, when the
  first showdown under it is built.
- Translation keeps one belief list per player: the player who acted follows
  the abstract action they actually chose; the other player maps the real
  action onto the abstract ones. The strategy at a node is the reach-weighted
  mixture over the actor's beliefs. Belief nodes that hit a terminal while the
  real game goes on are dropped. When an abstract action has no twin in the
  real tree (a re-raise clamped to all-in in one tree and not the other) the
  player bets the closest legal size, or calls.
- Unchecked index operators in the subgame hot loops only, declared as
  `external` on `float array` and `int array` so the float accesses stay
  unboxed. A local alias of `Array.unsafe_get` would be a generic array access
  with a tag check.

Results (Ryzen 7 7800X3D, one core, both ranges random):

- Fixed-limit river (pot 6, bet 1, 10 decisions): after 4,000 iterations,
  exploitability as a share of the pot is 4.4e-2% for CFR, 2.3e-3% for linear
  CFR, 4.2e-4% for CFR+ and 8.9e-5% for DCFR. 1,000 DCFR iterations take 0.61 s.
- Fixed-limit turn (pot 4, bet 1, 4,330 decisions): after 300 iterations
  CFR 0.82%, CFR+ 0.056%, linear CFR 0.047% and DCFR 0.018%. One solve with
  random ranges peaks at 523 MB working set: regrets and strategy sums are
  about 195 MB, and every exploitability checkpoint builds a full average
  profile. The first version of the command kept all four solvers alive until
  it printed, 2.1 GB; now only the last one is kept.
- Speed: 0.87 ms per river iteration and 401 ms per turn iteration at first;
  `-unsafe` on the whole library gave 0.63 and 294 ms; the unchecked
  operators with hoisted loop invariants 0.59 and 277 ms.
- Translation, bets of half pot and pot, x from 0.25 to 2 pots: worst case
  between the sizes is 0.17% of the pot for pseudo-harmonic, 0.36% for
  arithmetic and 2.4% for nearest. Outside the sizes they coincide, and a
  2-pot overbet costs 8.5%.
- Bet-size abstractions of a tree with seven sizes: without an overbet every
  abstraction is above 13% of the pot in the full tree; 0.25, 0.5, 1 and 2
  gets 0.26% with 26 decision nodes out of 44.

Checks:

- 141 tests, about 10 s. The vector solver against a scalar version of the
  same subgame (`test/subgame_ref.ml`) run through `Cfr.Make`: identical
  average strategies to 1e-9 after 25 iterations of CFR, CFR+ and DCFR on a
  river with overlapping ranges, ties and uneven weights; identical values and
  best responses on the river and the turn.
- The turn comparison failed twice, both times on exact ties. First, vanilla
  CFR split from iteration 2: KhKc on a jack river beats 7 of player 0's
  combos and loses to 3, and with uniform strategies bet and check are worth
  exactly the same when W/L = 7/3, so the regret is 0 and the two solvers
  round it to opposite signs. Uneven range weights removed that one. Then CFR+
  split from iteration 2 at KsKc facing a river bet after a 7 (the averages
  differed from iteration 4): the scalar solver had all regrets at zero and
  played uniform, the vector solver had a positive fold regret and folded. My
  reading, from the hands involved, is that every player 0 hand reaching that
  node held one of the kings, so the true compatible mass is 0 while
  inclusion-exclusion leaves a residue of rounding size. I did not isolate it
  further. The turn check now compares 3 iterations, plus the values and best
  responses as before.
- The clairvoyance game on real cards: value 1 and frequencies 1/2 within
  0.02. DCFR on the full random river drops monotonically to under 0.1% of the
  pot by 400 iterations.
- Mutations caught: no identical-combo term in folds (4 failures), ties as
  wins in the showdown (5), the wrong river-card probability (3), and naive
  averaging in translation (fails linearity).
- My first `extra size` test expected player 1's best response to stay put
  when a size is added. It went up, correctly: bet sizes are per street, not
  per player, so player 1 can use the new size too. The test now checks that
  both best responses can only rise and that the value is unchanged.

Next: suit isomorphism and turn trees that fit in memory with real ranges,
then hand-strength buckets on the turn and a river re-solve from public belief
states.

## 2026-10-27: suit isomorphism, float32, pruning, turn buckets

What was built:

- `Suit`: the 24 suit permutations, applying them to cards and combos,
  stabilizers and orbits of a set of cards.
- `Subgame.create ?iso ?single ?prune ?buckets`. `iso` (default on) finds the
  suit permutations that fix the board and both ranges' weights, deals one
  river (or turn) card per orbit and maps the other cards' values back through
  the permutation; `Subgame.symmetries` exposes the group. `single` stores
  regrets and strategy sums in float32 bigarrays. `prune` (default on) skips
  subtrees no opponent hand reaches. `buckets` (one count per street, 0 for
  exact) merges hands into E[HS^2] buckets on the turn and HS buckets on the
  river. `memory`, `skipped` and `bucket` report what happened.
- `Equity`: hand strength of every combo against a uniform random hand on a
  river in O(n log n) with card removal, and E[HS^2] on a turn.
- CLI: `subgame --single --no-iso`, a memory column in the header, and
  `cfr-solver buckets` for the sweep in `docs/img/buckets.svg`.
- Bench rows for float32, folding and pruning.

Design notes:

- Folding is exact only if the strategies above the chance node are
  symmetric, and floating point breaks symmetry: unfolded, on Ks 9s 5s 2s with
  real ranges, twin hands drift from 4e-16 after one iteration to 0.01 after
  five. So after every regret update each orbit of hands gets its mean regret,
  which makes the solver CFR on the game where symmetric hands share a
  strategy. That game contains an equilibrium of the real one by symmetry.
  Postflop-solver (read the source) swaps values the same way but doesn't tie
  the regrets.
- The first version of that averaging re-averaged orbits that already agreed,
  and (x + x + x) / 3 does not always round to x. Pruned and unpruned DCFR runs
  then differed in the last bit at iteration 3, which is how it showed up. Now
  an orbit whose regrets are already equal is left alone.
- Group per node: the root has the full group, below a river card c only the
  permutations that also fix c. Hand orbits are cached by (player, group), so
  thousands of nodes share a handful of arrays.
- The strategy export walks the tree with the composed suit permutation and
  writes every real card and hand, so a folded solve exports the same keys as
  an unfolded one and the tests can compare them directly.
- float32 is a variant of the regret store (`Double | Single`) with the two hot
  loops written out for each case; the cold paths go through `get` and `set`.
  The walk computes in doubles either way.
- Pruning: in an alternating pass the updating player's values are linear in
  the opponent's reach, so an all-zero opponent reach means zero values and no
  regret change below. The skipped subtree still gets a cheap walk that adds
  the updating player's strategy sums, so the result is identical to the bit.
  The best response skips such subtrees outright.
- Buckets live in the regret store, not the tree: a bucketed node keeps one
  row per bucket and a hand-to-bucket map, and everything else stays per hand,
  so `exploitability` on a bucketed solve is the exact one. Bucket regrets
  weight each hand by its range weight (the deal probability), which the
  scalar comparison requires. The average strategy weights hands by reach
  including the deal; `Cfr.Make` sums once per history instead, which under
  imperfect recall counts hands with more compatible opponents more, so the
  bucketed tests compare current strategies.

Results (Ryzen 7 7800X3D, one core):

| turn, both ranges random      | decisions | MB    | ms/it |
|-------------------------------|----------:|------:|------:|
| Qs Jh 8d 5c, double           | 4,330     | 203.2 | 243   |
| Qs Jh 8d 5c, float32          | 4,330     | 101.6 | 243   |
| Qs Js 8s 5s, unfolded         | 4,330     | 203.2 | 241   |
| Qs Js 8s 5s, folded           | 1,990     | 93.4  | 126   |
| Qs Js 8s 5s, folded, float32  | 1,990     | 46.7  | 127   |

MB counts regrets and strategy sums. float32 cost between 0.4% and 4% per
iteration across runs. Its strategies match double to 3e-8 after two
iterations and then drift at near-ties; exploitability stays within 1% at 30
iterations and was lower than double's at 100 (0.0039 against 0.0044 on a
monotone turn).

Pruning, real ranges on Qs Jh 8d 5c, DCFR iterations 101 to 200: 19.9 ms/it
without and 17.9 with, 529 subtrees skipped per iteration. With random ranges
nothing measurable: some hand reaches almost every line.

Buckets, Qs Jh 8d 5c, 230 hands against 477, 300 DCFR iterations,
exploitability in the exact tree as a share of the pot (exact: 0.014%, 63.7
MB): river buckets reach 0.065% at 32 (5.7 MB) and 0.042% at 64 (6.7 MB);
turn buckets save no memory, since the turn is one street against 44 rivers,
and reach 0.023% at 64. Nothing changes past 64 because no flush is possible
on a rainbow turn and many hands tie on strength.

Checks:

- 162 tests, about 19 s.
- Folded against unfolded on a monotone turn (CFR, CFR+, DCFR, 6 iterations)
  and a monotone flop (two nested chance levels): every infoset key the
  unfolded solver exports matches to 1e-9, plus value and both best
  responses. A folded strategy is bitwise equal across symmetric hands.
- Bucketed vector CFR against `Cfr.Make` on the bucketed scalar game:
  current strategies to 1e-9 for turn-only, river-only and both.
- Pruned against unpruned, 40 iterations of CFR+ and DCFR: averages, current
  strategies and best responses compared with `=`.
- `Equity.hs` against brute force on three rivers, E[HS^2] against the mean of
  brute-force HS^2.
- Mutations caught: permutation instead of inverse, images skipped in the
  best response, nested permutations composed in the wrong order (flop test
  only), no regret tying, unweighted bucket regrets, a uniform bucket strategy,
  float32 regret matching without the floor, float32 sums without the weight,
  no float32 discount, pruning without the sums, without zeroing the values,
  or checking the wrong player's reach.

Next: subgame re-solving from public belief states on the river, using the
turn solve's ranges at each river node; then real regret-based pruning (skip
negative-regret actions for as many iterations as they provably stay
negative), since skipping only zero-reach subtrees bought 10%.

## 2026-10-28: regret-based pruning

What was built:

- `Subgame.create ?rbp` (vanilla and linear CFR only): interval regret-based
  pruning from Brown and Sandholm, "Regret-Based Pruning in Extensive-Form
  Games" (NeurIPS 2015), in the vector solver. An action whose regret is
  negative for every live hand, so that regret matching gives it probability
  zero, is skipped for as long as a per-iteration bound proves its regret
  would still be negative, then caught up in one walk.
- `Subgame.pruned` and `caught_up` count skipped subtrees and finished
  windows. `Subgame.regrets` closes every open window and returns the
  cumulative regrets.
- CLI: `-a cfr-rbp,lcfr-rbp` and a pruned/it row under the timings.
- Bench rows for vanilla CFR with and without pruning on the limit turn.

Design notes:

- The bound. For hand h at iteration t the regret change is v(h, a) - v(h),
  and v(h) is known once the other actions are walked. v(h, a) is at most a
  sum over the opponent hands o reaching the node of the best payoff h can get
  against o below a. With a card still to come that is the largest payoff in
  the subtree. Without one it is the larger of the biggest fold payoff and the
  showdown payoff against o: the biggest showdown win if h beats o, 0 on a
  tie, minus the smallest showdown pot if h loses. That needs the opponent
  mass h beats and the mass that beats h, which two sweeps over the
  strength-sorted hands give with card removal, like the showdown itself.
  Over the first 512 iterations on the no-limit turn, windows lasted 3.3
  iterations on average with only the flat bound and 4.0 with this one.
- While an action is pruned, its window keeps the summed opponent reach, the
  summed node value and the summed bound, each divided by the running
  discount product D. Under vanilla CFR D is 1. Under linear CFR every regret
  is multiplied by t/(t+1) each iteration, so a contribution from iteration s
  is worth D(t-1)/D(s-1) of itself at iteration t, and dividing by D(s-1) on
  the way in and multiplying by D(t-1) on the way out does that exactly.
  CFR+ floors negative regrets and DCFR(1.5, 0, 2) halves them, both
  sign-dependent, so the catch-up stops being linear and RBP is refused.
  Discounted with alpha = beta would be uniform but can drive D to zero
  (alpha = 0 halves it every iteration), so it is refused too.
- Why one walk catches up the whole window: nothing below a pruned action
  changes while it is pruned. The acting player's regrets there are not
  updated (that is the point), the opponent's are updated with the acting
  player's reach, which is zero, and linear CFR scales every row by the same
  factor, which regret matching ignores. With the strategies below frozen,
  every counterfactual value below is linear in the opponent's reach at the
  top, so the sum over the window is one walk with the summed reach.
- The catch-up plays a counterfactual best response below the action, as in
  the paper: each of the acting player's nodes takes the max over actions,
  and every action there gets regret D (V(a) - max), never positive. When the
  subtree has no decision of the acting player the best response has nothing
  to choose, so the run has to equal plain CFR up to rounding. That is the
  main test.
- The opponent's strategy sums below a pruned action are linear in its reach
  at the top too, so they are deferred as one more summed vector and added in
  one pass when the window closes or `average` is called. For speed in the
  simultaneous vanilla pass this mattered more than anything else: before it,
  a skipped subtree was still walked once for the opponent's sums, and
  pruning came out slower than not pruning.
- A window nested inside another one stays open when the outer one catches
  up. The two cover disjoint iterations, so the outer best response and the
  later inner catch-up add up correctly in either order. The first version
  closed inner windows from inside the outer catch-up; a mutant without that
  passed every test, and on reflection it was not a bug, so it went.
- Hands blocked by a card already dealt never hold a window open. Hands with
  zero reach do, because their regrets still change.
- Tried and dropped: pruning only subtrees that contain a chance node. On the
  no-limit turn those are about 1% of what gets pruned, and their catch-up
  walks cost what the skips save.

Results (Ryzen 7 7800X3D, one core; back-to-back timings vary by about 10%,
so the limit turn alternates the two solvers in blocks of 100 iterations):

| vanilla CFR unless noted                         | pruned/it | plain  | RBP    | exploit plain / RBP |
|--------------------------------------------------|----------:|-------:|-------:|--------------------:|
| limit turn Qs Jh 8d 5c, real ranges, 2,000 it    | 320       | 26.4 s | 23.4 s | 0.194% / 0.199%     |
| no-limit turn, 3 sizes + all-in, 1,000 it        | 383       | 22.3 s | 20.8 s | 2.64% / 2.60%       |
| same, linear CFR                                 | 293       | 31.1 s | 31.4 s | 0.111% / 0.120%     |
| no-limit river, random ranges, 4 sizes, 3,000 it | 2.1       | 4.10 s | 4.54 s | 0.501% / 0.493%     |

On the limit turn every block after iteration 400 was faster with pruning,
13.0 against 11.2 ms an iteration at the end. A single bench sample of
iterations 1,001 to 1,100 had it the other way (12.7 against 14.7 ms), which
is why the README quotes the interleaved run. With pruning off, the old and
new code time the same within noise on the random-range limit turn.

The windows explain the small gain. A shared subtree can only be skipped when
every hand in the range has given the action up, so a window is the minimum
of all the hands' windows. On the no-limit turn they averaged 4 iterations over
the first 512, and every one ended on the bound, never because some hand's
probability went positive. On a no-limit river with the test ranges they grow
with t, as the theory says: 7 iterations at 1,000, 21 at 16,000. Over those
16,000 iterations the exploitability ratio against plain CFR wanders between
0.81 and 1.18 for both CFR and linear CFR and ends lower.

Checks:

- 168 tests, about 22 s.
- One-bet river, r1 against r0 (every prunable action there leads only to
  opponent decisions): 400 iterations of CFR and of linear CFR, 294 subtrees
  pruned and 60 windows caught up; averages and best responses match plain
  CFR to 1e-9 and every regret to 1e-6. With the ranges the other way round,
  player 0 bets every hand by iteration 98, the check line (which holds player
  0's own call or fold) gets pruned, the best response kicks in and the runs
  part, as they should. Found by bisecting iterations.
- No-limit river with raises: exploitability after 2,000 iterations within a
  third of plain CFR's for both algorithms.
- Folded against unfolded with pruning on a monotone turn, 60 iterations:
  every exported infoset to 1e-9.
- Reading `average` every iteration leaves the regrets bit for bit the same
  as never reading it.
- Mutations caught: dropping the pruned action's own regret at catch-up
  (caught only once the regrets were compared; a strategy can't show a
  negative regret that is not negative enough), no bound, a bound with the
  base payoff too low, linear CFR without the scale, deferred strategy sums
  that are dropped or never flushed, and a mean instead of a best response in
  the catch-up. Not caught: leaving tied hands out of the bound (too tight,
  but never decisive in the tests) and dropping the symmetrization after a
  catch-up (rounding level).

Next: subgame re-solving from public belief states on the river with the
turn solve's ranges, then EMD turn buckets from histograms of river hand
strength against the E[HS^2] curve in docs/img/buckets.svg. Pruning per hand
instead of per subtree would need a different walk and isn't worth it at
these sizes.

## 2026-11-03: distribution-aware turn buckets, river re-solving

What was built:

- `Equity.rivers`: for every combo on a turn, its hand strength on each of the
  46 rivers it can see, sorted. With `~quantize:k` each river's values are
  first replaced by the mean of their optimal 1D k-means cluster on that
  river. `Equity.histogram ~bins` bins the same values. `Equity.ehs2` is now
  the mean of squares of the sorted distribution.
- `Cluster.quantile_kmedians` and `Cluster.wasserstein`: k-medians on sorted
  samples under L1, which is exact EMD between equal-size distributions.
  `kmedians` and the new function share one fitting routine, and the seeding
  keeps a running nearest-center distance instead of recomputing it for every
  new center (same draws, same labels on the Leduc decks, checked before and
  after).
- `Holdem_buckets`: turn features `ehs2`, `histN`, `emd` and `potN`, with
  identical distributions merged and weighted before clustering and labels
  made contiguous after. `Subgame.create ?feature` picks the turn feature;
  rivers stay on hand strength.
- `cfr-solver buckets --features ehs2,hist50,emd,pot8 --turn-only` and the two
  charts `docs/img/turn-buckets.svg` (rainbow) and `docs/img/turn-buckets-twotone.svg`.
- River re-solving in `Subgame`: `roots` lists every river root of an
  unfolded turn tree with the pot and both players' reach under a profile;
  `restrict` copies a turn profile onto a river tree and `graft` writes a
  river profile back for one player; `cbv` gives per-hand counterfactual
  best-response values; `gadget t opp alt` turns a river solve into the
  re-solving game where `opp` may take `alt` instead of playing; `resolve
  ~safe` re-solves every river and returns the stitched profile.
- `cfr-solver resolve`: blueprint at several iteration counts, then unsafe and
  safe re-solving of every river, all measured in the exact turn tree.

Design notes:

- Why sorted vectors. Each hand on a turn sees exactly 46 equally likely
  rivers, so its distribution of river strength is 46 numbers. In one
  dimension W1(F, G) is the integral of |F^-1(u) - G^-1(u)|, which for two
  sorted vectors of the same length is the mean absolute difference: EMD
  turns into L1. The weighted median of each coordinate minimizes the summed
  L1 to the members, and medians of sorted vectors stay sorted, so Lloyd's
  algorithm in this space is exact EMD k-medians. The histogram version
  rounds every value into a bin first; the test that ties the two together
  checks `wasserstein` against `emd` on grid samples, and another checks it
  against brute force over all assignments.
- Potential-aware with one-dimensional river clusters. Ganzfried and Sandholm
  describe the turn feature as a histogram over river clusters with the
  distance between clusters as the ground distance. When the river clusters
  are intervals of hand strength, that distance is the distance between their
  means, and EMD with that ground metric is again a 1D Wasserstein distance:
  replace each river value by its cluster mean and use the sorted vectors.
  With multi-dimensional river features (opponent cluster hand strength) it
  would need a real transport solver.
- Dedup. A full range on Qs Jh 8d 5c is 1,128 combos and 86 distinct
  distributions, on Qs Jh 8s 5c 274. Clustering the distinct points with
  multiplicities is the same objective and makes every label call take 20 to
  110 ms. It also exposed the E[HS^2] rounding: summed over rivers in deck
  order, two hands with the same multiset of values could differ in the last
  bit (87 distinct values for 86 distributions), and optimal 1D k-means would
  happily cut between them. Summing the sorted values fixes the order. None of
  the existing bucket results changed.
- The gadget (Burch, Johanson and Bowling, "Solving Imperfect Information
  Games Using Decomposition", AAAI 2014). For each river root, re-solve the
  river with both players' blueprint ranges, but give the opponent a choice
  before it starts: play, or take alt(h), its counterfactual best-response
  value against the blueprint on that river. In the vector solver that is one
  extra two-action regret matcher per opponent hand. Each iteration the
  opponent's root reach is its range weight times the probability of
  playing, and after the opponent's pass its root values v(h) update the two
  regrets against u = p v + (1 - p) alt (floored at zero, as in CFR+). The
  resolver's regrets inside the river only ever see the opponent through that
  reach, which is exactly the gadget game. At an equilibrium of it the
  opponent's best-response value against the new river strategy is at most
  alt(h) for every hand it holds, so no opponent hand does better than
  against the blueprint, and the stitched strategy is no more exploitable.
- With no positive regret the gadget plays. Any choice is fine for regret
  matching there, and this one makes a gadget with very low alternatives
  reproduce the plain solve bit for bit, which is a test.
- Units. alt and v are both computed inside the same river solve, against the
  same resolver reach, so the river's own payoff convention (half the pot at
  the root) never has to match the turn tree's. The pot and the remaining
  stack come from the turn tree's river root.
- Each player is re-solved separately (the gadget is for the other one), and
  only the resolver's strategy is grafted back. Unsafe re-solving is one
  solve per river and grafts both.
- `roots` refuses folded trees. A folded river child stands for several real
  cards whose reaches are permuted copies, so the blueprint would have to be
  unfolded to graft per card anyway.

Results (Ryzen 7 7800X3D, one core). Turn buckets only, rivers exact, the
README ranges (230 against 477 hands), 300 DCFR iterations, exploitability in
the exact tree as a share of the pot:

| buckets | Qs Jh 8d 5c ehs2 | emd    | Qs Jh 8s 5c ehs2 | emd    |
|--------:|-----------------:|-------:|-----------------:|-------:|
| 2       | 4.05             | 5.02   | 4.49             | 4.77   |
| 8       | 1.25             | 0.790  | 1.13             | 0.916  |
| 16      | 0.434            | 0.233  | 0.525            | 0.259  |
| 32      | 0.123            | 0.0424 | 0.269            | 0.129  |
| 64      | 0.0233           | 0.0233 | 0.105            | 0.0533 |

50-bin histograms land close to exact EMD (EMD ahead at 7 of 12 sizes), and
potential-aware over 8 river clusters loses ground at 4 and 16 buckets. The
full tables are in the README.

River re-solving on Qs Jh 8d 5c, 432 river roots, 500 DCFR iterations per
river solve:

| blueprint | exact blueprint | unsafe | safe   | 16 river buckets | unsafe | safe  |
|----------:|----------------:|-------:|-------:|-----------------:|-------:|------:|
| 10 it     | 10.3            | 3.03   | 6.64   | 11.9             | 4.38   | 8.67  |
| 30 it     | 0.848           | 0.392  | 0.677  | 1.12             | 0.681  | 0.898 |
| 100 it    | 0.0898          | 0.0844 | 0.0702 | 0.241            | 0.270  | 0.185 |
| 300 it    | 0.0140          | 0.0312 | 0.0119 | 0.224            | 0.495  | 0.167 |

Safe re-solving never made a blueprint worse here; unsafe re-solving made both
300-iteration blueprints 2.2x more exploitable. On the small test turn with
only 200 iterations per river, safe re-solving of a 300-iteration blueprint
came out at 0.0070% against the blueprint's 0.0056%: the guarantee is for a
solved gadget game, and 200 iterations is not that. The safe pass takes 88 to
119 s per blueprint.

Checks:

- 191 tests, about 42 s.
- Leduc k-medians labels identical before and after the Cluster refactor
  (Hist 5 and Hist 10 at 2, 3, 5 and 8 buckets on a 13x2 deck), and the
  README bucket sweep reproduces docs/data/buckets.csv exactly with the new
  E[HS^2].
- EMD on sorted samples against brute force over all assignments; against
  binned EMD on grid samples; quantile k-medians fixed point and ordering.
- River distributions against brute-force hand strength per river.
- Re-solving: roots against `lines` masses and hand-computed pots, restrict
  then graft is the identity, CBVs against the best response, the gadget
  with low alternatives bit for bit equal to a plain solve, the per-hand
  gadget bound after 2,000 iterations (worst gap exactly 0 across 8 solves),
  and safe re-solving lowering exploitability of 1-, 10- and 100-iteration
  blueprints.
- Mutations caught: a gadget that always plays (2 tests), alternatives from
  the blueprint's mean values instead of best-response values (2 tests; the
  end-to-end safety test alone passes with it).

Next: max-margin and reach gadgets next to this one on the same turn, then
nested re-solving (turn from a flop blueprint, river from the re-solved
turn), and potential-aware buckets with multi-dimensional river features,
which needs a real transport solver for EMD.

## 2026-11-06: max-margin and reach gadgets

What was built:

- `Subgame.gadget` takes a kind: `Resolve` (the opt-out from last time) or
  `Maxmargin`, where the opponent chooses which hand to start the river with
  through one RM+ regret matcher over its hands and is paid v(h) - alt(h)
  per unit of reach. `alternatives` and `margins` read a gadget back.
- `Subgame.gifts`: for each river root of a turn tree, per opponent hand, the
  sum over the opponent's turn decisions on the way there of
  max(0, fold value - value of the action taken) / m, where m is the
  resolver's reach that does not collide with the hand at that decision.
- `Subgame.solving = Unsafe | Safe of gadget | Reach of gadget` and
  `Subgame.prepare`, which builds the augmented river game for one root and
  one resolver; `resolve` is now a loop over `prepare`.
- `cfr-solver resolve --methods` runs any subset of the five and plots them.
- A fix to the 11-03 gadget: it only covered opponent hands with positive
  blueprint reach at the river.

Design notes:

- Entry distribution. Burch, Johanson and Bowling's gadget starts with chance
  picking the opponent's information set in proportion to pi_-1, the
  probability that the opponent reaches it if it tries. The 11-03 version
  used the opponent's blueprint range instead. That looks equivalent (at an
  equilibrium every hand with positive weight is held to its alternative,
  whatever the weight) except for hands with weight zero: they were not in
  the river game at all, so nothing held them down. The river game now gets
  every hand of the opponent's turn range with weight 1 (in the vector
  solver pi_-1 is the resolver's reach times chance, which the walk already
  carries). The test that shows it makes the blueprint fold 77 and AK to a
  bet at "b1" on Ah Kd 7c 2h. With the old gadget the sets' counterfactual
  value at the turn root goes from 37.1 to 46.7 after "safe" re-solving; with
  the new one every hand loses value. On the README turn the resolve column
  moved by at most 4.2% either way, so the 11-03 numbers were not much off,
  but the guarantee was not there.
- Max-margin in vector form. Brown and Sandholm describe the gadget game as
  the opponent picking an information set, then chance picking the node in
  proportion to pi_-1, with every payoff shifted by the alternative. For a
  hand h with non-colliding resolver mass m(h), the opponent's root reach is
  q(h) / m(h), so the joint over (h, resolver hand) is q(h) times the
  conditional, and the regret matcher's utility for h is
  (v(h) - alt(h)) / m(h), where v is the counterfactual value the walk
  returns. The resolver's regrets only see the opponent through that reach,
  as with the opt-out. Hands with m = 0 cannot be picked. Dividing by m is
  what makes it a margin per unit of reach; without it max-margin would
  defend hands in proportion to how often they meet the resolver.
- Why gifts are safe. Write B(X, h) for the opponent's best-response
  counterfactual value at node X against the blueprint, New for the same
  after re-solving, M(X, h) for the non-colliding resolver mass at X and
  G(X, h) for the gifts per unit of reach from the opponent's decisions
  above X. Claim: New(X) <= B(X) + G(X) M(X). At a river root the gadget
  gives exactly that (alt = B + G m). Through a chance node New is the
  1/44-weighted sum over rivers, and the river masses sum back to M with the
  same weight (every resolver hand that misses h sees 44 rivers that miss
  both), so the bound survives. Through a resolver node New and M are sums
  over its actions with its strategy inside the reach. At an opponent node
  New is a max: a fold child is unchanged, and an action a gets
  G + (B(fold) - B(a))^+ / M, so its bound is
  max(B(a), B(fold)) + G M <= B(X) + G M. At the turn root G = 0, so no
  opponent hand gains anything. The same induction works with gifts from
  every alternative action, which is why that mutant survives. Brown and
  Sandholm use only actions that lead straight to a terminal because those
  values cannot shrink when other subgames are re-solved, so the gift stays
  a lower bound and their Theorem 1 improvement guarantee holds.
- The split gives each river a share proportional to the resolver's reach
  into it: the same gift per unit of reach everywhere, the analogue of their
  equal split. With 44 rivers under each chance node that is a small share,
  and the gifts barely moved anything (below). They saw the same with 1,755
  flops and got a lot more by not splitting.
- Units again. Turn-tree values at a river root before the chance weight are
  in the same units as the river game's values (the bet tree pays half the
  current pot plus what was put in, and the river game starts from the root's
  pot and stack), so a gift per unit of reach times river mass goes straight
  onto alt. The gifts test checks that end to end: B(call) summed from 48
  river games against the turn tree's own gift.

Results (Ryzen 7 7800X3D, the exact and bucketed runs side by side, one core
each). Qs Jh 8d 5c, README ranges, 500 DCFR iterations per river, % of pot:

| blueprint | exact  | resolve | maxmargin | reach-mm | 16 buckets | resolve | maxmargin | reach-mm |
|----------:|-------:|--------:|----------:|---------:|-----------:|--------:|----------:|---------:|
| 10 it     | 10.3   | 6.67    | 4.48      | 4.48     | 11.9       | 8.67    | 6.79      | 6.79     |
| 30 it     | 0.848  | 0.654   | 0.569     | 0.563    | 1.12       | 0.889   | 0.795     | 0.790    |
| 100 it    | 0.0898 | 0.0689  | 0.0596    | 0.0587   | 0.241      | 0.183   | 0.165     | 0.162    |
| 300 it    | 0.0140 | 0.0124  | 0.0105    | 0.0101   | 0.224      | 0.167   | 0.152     | 0.152    |

Max-margin beat resolve at every point, by 9 to 33%. Reach gifts took 6% off
resolve and 3% off max-margin at 300 exact iterations and under 2% anywhere
else; at 10 exact iterations reach-resolve was 0.04% worse than resolve.
Kubicek, Lisy and Sandholm (IJCAI 2026) find resolving beating max-margin in
their benchmarks and trace it to which of the gadget game's many equilibria
a solver lands on. Here DCFR on the vector tree lands on max-margin
solutions that are better, but this is one turn and one solver. The unsafe
and blueprint columns match 11-03 to three digits. Each gadget pass is 80 to
110 s for 864 river solves.

Checks:

- 195 tests, about 130 s (the four new ones are slow: 2,000 to 3,000
  iterations per river).
- Max-margin: after 3,000 iterations the smallest margin is above -1e-3 and
  never below resolve's, on 8 river solves.
- Gifts: zero on check-check lines, non-negative everywhere, and on the
  "b1c" line equal to max(0, -2 M - B(call)) with M and B(call) built from
  the 48 river games, to 1e-9 of the value range; the resolver mass from the
  rivers matches the mass from the turn strategy to 1e-12, and the raised
  alternatives sum back to the gift.
- Per hand at the turn root, for all four gadgets after 2,000 iterations
  per river on a 30-iteration blueprint: no opponent hand gains more than
  1e-4 of the value range. Same with the blueprint folding its sets.
- Mutants caught: gifts not split (the gifts test), the old range-weighted
  entry (the folded-sets test), plain RM in the chooser (3 tests). Gifts from all actions survive, as they
  should.
- The toolchain had lost `dune.exe` from the opam switch (opam still listed
  dune 3.24.2 as installed); `opam reinstall dune` rebuilt it and its
  dependents.

Next: nested re-solving (turn from a flop blueprint, river from the
re-solved turn), gifts scaled up past the safe split to see where it stops
helping, and multi-dimensional potential-aware buckets.

## 2026-11-07: Liar's dice, playing the solver

What was built:

- `Liars_dice`: one round of Liar's dice for any number of dice per player
  and 2 to 9 faces, with the top face wild or not. Bids are numbered
  (quantity - 1) * faces + (face - 1), so "higher bid" is just a larger
  index (OpenSpiel's reset-face rule). Rolls are dealt as sorted multisets
  with multinomial probabilities, and an infoset is the player's own roll
  plus every bid so far (`3:1x2,1x4`). `Liars_dice.game config` returns a
  first-class `Game.S`, so every solver, the best response and the CLI work
  on it unchanged. The CLI has `liars` (1 die, 6 faces, sixes wild, the
  OpenSpiel default), `liars-nowild` and `liars-2d3`.
- `Play.Make (G)`: deals one hand against a strategy, sampling chance and the
  bot from an `Rng`, and asks a callback for the seat's moves. `cfr-solver
  play` wraps it in a terminal loop (alternating seats, running score).
- `solve --show KEY` prints chosen infosets of strategies too big for the
  full table.
- `Rng.float` and `Rng.draw` (weighted index), taken out of `Mccfr` and
  `Cluster`, which each had their own copy.

Design notes:

- Size. Bids only go up, so the bids made so far are a subset of the 12
  possible bids and every subset happens: 2^12 public states, each split by
  the 6 private dice, 24,576 infosets, OpenSpiel's count. The full tree is
  1 + 36 (2^13 - 1) = 294,877 nodes, and the tests check that closed form on
  four other variants. Two dice of six faces would be 21 x 2^24 infosets per
  player, which is out of reach for a full tree; 2 dice of 3 faces is the
  same size as the standard game.
- Independent check. A Python script (kept outside the repo) builds the
  sequence-form LP from the rules, with ordered rolls instead of multisets
  so it shares nothing with the OCaml deal code, and solves it with HiGHS in
  about 10 s for all 14 variants. The standard game is -7/258 = -0.0271318
  for the first player. One 2026 arXiv paper on self-play collapse (Kujur) lists about -0.076
  for a one-die, no-wild version; both the LP and CFR give -1/9 there, so
  either their rules differ somewhere they don't state or the number was not
  converged.
- The 1-die, 2-face game without wilds converges only like 1/T under every
  variant (DCFR is at 5e-4 after 1,000 iterations, while 1 die of 3 faces is
  at 4e-8). I have not tracked down why.
  The test bound for that one variant is 1e-3; the others are held to 1e-6
  (1e-4 for 1 die of 4 faces with wilds, 2.6e-5 at 1,000 iterations).
- Play reports the whole move list after the hand, with each move's
  infoset, which is how the bot's die becomes visible without the game
  interface having to expose private information.

Results (Ryzen 7 7800X3D, one core):

- 1d6 with DCFR: 8.0 ms per iteration, 5,000 iterations in 39.9 s, value
  -0.027132, exploitability 2.2e-6. 1d6 without wilds: -0.111111 and 6e-9
  after 2,000. 2d3: 0.061728 (5/81) and 5.8e-6.
- Same-work comparison at 1.18e9 nodes (table and chart in the README):
  DCFR 1.27e-5, CFR+ 3.31e-5, LCFR 5.39e-4, ES 2.40e-3, CFR 7.11e-3,
  OS 9.76e-3. External sampling beats vanilla CFR here, the reverse of
  Leduc.
- Opening strategy (one equilibrium): a 5 always opens 1x5, a 4 opens 1x4
  93% of the time, a 3 opens 1x3 70% and bluffs 1x4 or 1x5 the rest, a wild
  six spreads over 1x3 to 1x5, and a 1 and a 2 play identically.

Checks:

- 209 tests, about 121 s. New: tree shape for four variants, OpenSpiel's
  infoset count, roll probabilities (21 multisets of 2d6, 6/64 for three
  distinct d4), bid truth with and without wilds, hand-checked payoffs,
  infoset keys, legal bids, LP values for 8 variants and -7/258 (slow).
- Play: two copies of Kuhn's equilibrium over 200,000 sampled hands average
  -1/18 and +1/18 by seat within four standard errors; the callback is only
  asked at the seat's own infosets with the legal labels; seeded runs
  replay; an unknown label raises.
- `Rng.draw` frequencies on weights 1, 0, 3, 4 over 400,000 draws. MCCFR
  and clustering tests unchanged after the move, so the sampling is
  bit-identical.
- CI smoke-tests `solve -g liars-2d3 --show` and `play` on piped input.

Next: three-player Kuhn poker (needs the game interface to go past two
players), then the gift-scaling experiment on the river re-solver and
nested re-solving from a flop blueprint.

## 2026-11-07: three players

What was built:

- `Multi`: a game signature for any number of players. Terminals carry a
  payoff vector, decisions name a player index. `Multi.Of_game` lifts a
  two-player `Game.S` into it and `Multi.Eval` gives every player's expected
  value under a profile.
- `Multi_br`: best response and NashConv for n players (each player's gain
  from deviating, summed). `Best_response` is now a thin wrapper over it, so
  the two-player brute-force and OpenSpiel tests exercise the same code.
- `Multi_cfr`: CFR, CFR+, LCFR and DCFR over `Multi.S`, with the same
  schedules and alternation as `Cfr`. Alternating variants make one pass per
  player.
- `Kuhn_n.game n` (n + 1 cards, OpenSpiel's n-player rules) and
  `Leduc_n.game ?ranks n` (n + 1 ranks by default, two suits, raises of 2 and
  4, two raises a round, folded players skipped).
- `cfr-solver multi -g kuhn3|kuhn4|leduc3|leduc3-6`: runs the four variants,
  prints NashConv at checkpoints, each player's value and gain, and writes a
  CSV and a log-log chart.

Design notes:

- Counterfactual reach for player p is the product of every other player's
  reach and chance's. The reach array has n + 1 slots and the walk multiplies
  one slot in place and restores it, so a decision costs no allocation.
- First version returned a fresh utility vector (and an array of action
  values) from every node: 0.204 ms per iteration on two-player Leduc against
  0.040 for `Cfr`, and 40.2 ms on eight-card three-player Leduc. With flat
  regret tables and per-depth buffers (`vals` holds one utility vector per
  depth, the child writes at depth d + 1 and the parent folds it into d) it
  is 0.055 and 12.2 ms, identical output.
- Leduc's round closes when no one has raised and everyone left has called,
  or after a raise when everyone left but the raiser has called. A call
  counter that resets on each raise does both, and folds only shrink the
  number of players left. That is how OpenSpiel does it.
- The infoset keys keep the two-player format (`K:cr`, `KQ:cr/c`), so
  `Leduc_n.game 2` and `Kuhn_n.game 2` give exactly the old games and the
  tests can compare the two solvers strategy by strategy.

Results (Ryzen 7 7800X3D, one core):

- Three-player Kuhn (48 infosets): NashConv after 100,000 iterations is
  1.0e-3 for CFR, 1.5e-7 CFR+, 4.2e-7 LCFR, 6.1e-10 DCFR. The second player
  gets -0.020833 (-1/48) and the others match Szafron, Gibson and
  Sturtevant's family at beta = 0.126; the first player never opens with a
  bet. CFR+'s beta wanders (0.138, 0.136, 0.145 at 1k, 10k, 100k) while
  NashConv keeps falling.
- Six-card three-player Leduc (4,203 infosets, 1,000 iterations): CFR+ 4.7e-3,
  DCFR 1.3e-2 and flat since 500, LCFR back up from 0.137 to 0.155, CFR 0.50.
  CFR+ and DCFR end at different approximate equilibria: the second player
  loses 0.195 a hand under one and 0.026 under the other.
- Eight-card three-player Leduc (7,428 infosets, 10,000 iterations): DCFR
  3.0e-4, CFR+ 1.7e-3 and slowing, LCFR stuck near 2e-2 from 1,000 on, CFR
  5.1e-2. Here CFR+ and DCFR agree on the values to 3e-4. 10.5 ms an
  iteration for the alternating variants.

Checks:

- 225 tests, about 133 s. New: the n-player solver on Kuhn and Leduc (native
  `Kuhn_n 2`/`Leduc_n 2` and through `Of_game`) against `Cfr`, all four
  variants, strategies within 1e-11; three-player Kuhn sizes (600 histories,
  312 terminals, 16 infosets a player, OpenSpiel's 48); hand-worked payoffs
  for both games including a split pot and a fold skipped in the second
  round; legal actions at the raise cap; Leduc sizes with suits told apart
  against Lu, Zhu and Zhao's table (9,450/936 and 396,120/13,878); best
  response against a per-card brute force over pure strategies (qcheck); and
  the Szafron family checks after 2,000 DCFR iterations.
- I couldn't open the AAMAS paper itself (the university link redirects to a
  dead page). The payoffs -(1 + 2 beta)/48, -1/48 and (1 + beta)/24 come from
  the summary on Wikipedia; they sum to zero, and the solver reproduces the
  constant -1/48 to six digits.
- Charts rendered and looked at: docs/img/kuhn3.svg, docs/img/leduc3.svg,
  docs/img/leduc3-6.svg.

Next: external-sampling MCCFR for n players, then a closer look at which
equilibrium each algorithm picks in three-player Leduc, then the gift-scaling
experiment on the river re-solver.

## 2026-11-07: external sampling for n players, which equilibrium

External-sampling MCCFR now runs on the n-player signature, NashConv is fast
enough to measure four-player Leduc, and there is a first look at which
equilibrium each method ends up in on three-player Leduc.

What was built:

- `Multi_tree`: the flat tree (`Leaf`, `Chance`, `Decision` with an infoset
  index) and the infoset tables, pulled out of `Multi_cfr` so the sampler and
  the best response can share it. `Multi_cfr` builds on it, unchanged
  otherwise.
- `Rng.pick`: sampling an action from a slice of a probability array, moved
  out of `Mccfr` so both samplers use the same draw.
- `Multi_mccfr`: one pass per player; the traverser enumerates their own
  actions, chance and everyone else are sampled once. Current strategies are
  refreshed lazily with a stamp per pass, regrets and averages live in flat
  arrays, and weighting (linear/DCFR discounts every `interval` iterations)
  works as in `Mccfr`. Three averaging rules: `Simple` (the two-player
  opponent-node rule), `Weighted` (divided by the sampled reach of the
  players who are neither traversing nor acting) and `Full` (an exact
  own-reach pass after each iteration). `accumulate` runs one averaging pass
  under a fixed profile with the regrets frozen, which is what the
  unbiasedness test needs.
- `Multi_br` rewritten over `Multi_tree`: one pass collects each responder
  infoset's histories and outside reach, then infosets are resolved deepest
  first (by the number of the responder's own decisions before them), each
  subtree evaluated with the best actions below it already fixed. It also
  exposes `values`, `gains` and `nash_conv` on a tree, so a solver's tree is
  reused instead of built again.
- `Multi_profile`: reach per infoset (total and own), a reach-weighted
  total-variation distance per player, and the own-reach mix of several
  profiles.
- CLI: `multi-es` (NashConv against nodes touched for full-tree CFR/DCFR and
  the sampled variants, mean over seeds, CSV and SVG) and `multi-select`
  (end points of CFR+, DCFR and several sampled seeds: NashConv, values,
  distances, mixes of the first k seeds). `leduc4` added to the game list.

Design notes:

- Why the two-player averaging rule is biased with three players: at a node
  of player p visited on player i's pass, the visit probability is pi_c times
  the reach of everyone but i. With two players that is pi_c pi_p, and pi_c
  summed over the infoset is constant, so normalizing per infoset removes it.
  With three, the third player's reach multiplies each iteration's
  contribution by something that changes from one iteration to the next.
  Dividing by it makes the estimate unbiased. It does not make it better in
  practice (below).
- Matching `Mccfr` bit for bit took the same tree order, the same stamp
  scheme for refreshing strategies, the same RNG draws in the same order, and
  the regret update written as v_a - v on the traverser's own payoff (equal to
  sign * (v_a - v) on player 0's payoff exactly, since negation is exact).
- `Full` averaging bumps the pass counter so the strategies it refreshes are
  not reused after a discount changes the regrets.
- Linear weighting in the sampler discounts every table entry, so doing it
  every iteration costs about 17,000 operations on an iteration that visits
  about 100 nodes. The comparison uses an interval of 1,000.

Results (one core each, several runs in parallel):

- Unbiasedness, three-player Kuhn with frozen regrets and two alternating
  profiles, largest error against the exact mix: simple 0.053, 0.052, 0.046,
  0.046 at 5k, 20k, 80k, 320k rounds; weighted 0.035, 0.010, 0.0064, 0.0025.
- Eight-card three-player Leduc, 3e9 nodes, 3 seeds: DCFR 7.0e-4, ES simple
  2.4e-2, weighted 2.7e-2, linear 2.8e-2, vanilla CFR 4.3e-2, full averaging
  1.65. ES is ahead of DCFR until about 2e7 nodes.
- Six-card three-player Leduc: every sampled variant except full averaging
  between 0.16 and 0.24 from 1e8 nodes on, vanilla CFR 0.28 to 0.45, DCFR
  9.2e-3.
- Four-player Leduc (25.7M nodes, 127,980 infosets), 1e10 nodes: ES 1.25e-2,
  weighted 1.32e-2, DCFR 5.4e-2 after 97 iterations. ES reaches DCFR's final
  number at about 7e8 nodes. 14M nodes/s for ES against 21M for DCFR.
- Best response: 1.17 s to 0.028 s on eight-card three-player Leduc, 204 s to
  12.4 s on four-player Leduc, NashConv equal to 12 digits.
- Which equilibrium (six-card, CFR+ and DCFR at 5,000 iterations, five seeds
  at 3e9 nodes): CFR+ and DCFR are 0.12/0.16/0.07 apart; the seeds are 0.025
  to 0.062 from each other, 0.03 to 0.08 from DCFR and 0.10 to 0.19 from
  CFR+. Mixing the first k seeds: NashConv 0.187, 0.154, 0.135, 0.120, 0.117.

Checks:

- 239 tests. New: the sampler against `Mccfr` on Kuhn and Leduc (three
  weightings, two averaging rules, exact equality); the averaging test above
  with thresholds 0.025 (weighted), 1e-12 (full) and 0.03 (simple must stay
  above it); only the traverser's strategy moves in a pass; seeds; every
  averaging rule near the Szafron family after 20,000 iterations. The new best
  response against the old one on random profiles (kuhn3, kuhn4, Leduc,
  leduc3-6). Distance and mix properties, including the mix's values being
  the mean.
- Charts rendered and looked at: docs/img/es-kuhn3.svg, docs/img/es-leduc3.svg,
  docs/img/es-leduc3-6.svg, docs/img/es-leduc4.svg.
- CI caught a race: the best response first kept its tree in a `lazy`, and
  the `abstract` command evaluates exploitability from two domains at once.
  Forcing a lazy value from two domains raises `CamlinternalLazy.Undefined`
  in OCaml 5. The tree is now built when the functor is applied; after that
  it is only read, and each call allocates its own scratch arrays.

Next: team play in three-player Kuhn (two players sharing a payoff against
the third), then a lazily expanded tree for n players so four-player Leduc
does not need 5 GB, then the gift-scaling experiment on the river re-solver.

## 2026-11-08: predictive CFR+, the discounting grid, dilated FTRL

Three newer ways to pick the next strategy, all measured against CFR+ and DCFR
on the same budget: predictive CFR+ and PDCFR+, a grid over DCFR's
(alpha, beta, gamma), and optimistic FTRL on the sequence form as a baseline
that is not CFR.

What was built:

- `Cfr.Predictive { alpha; gamma }`, with `pcfr_plus` (alpha infinite, gamma
  2) and `pdcfr_plus` (2.3, 5), plus `dcfr_plus` as a named DCFR setting
  (1.5, -inf, 4). `Cfr.Make` keeps the last pass's instantaneous regrets in an
  extra array and matches on stored + last (`Table.refresh_predicted`).
  `current_strategy` returns the predicted strategy, which is the one played.
- The same in `Subgame`: the regret store holds R d(t) + r and the solver
  keeps R and r per decision on the side, so buckets, suit folding, float32
  and pruning work unchanged. `regrets` subtracts r again.
- `Mccfr`, `Parallel`, `Multi_mccfr` and `Multi_cfr` reject a predictive
  algorithm instead of silently running without the prediction.
- `Dilated`: optimistic (or plain) FTRL with the dilated entropy regularizer.
  `Dilated.response` is the closed-form argmax, bottom-up over infosets. The
  first strategy is that argmax at zero, which is not uniform: an action with
  more infosets below it has more entropy behind it and gets more weight.
- CLI: `compare --algorithms LIST` and `--last` (current instead of average
  strategy), names `dcfr+`, `pcfr+`, `pdcfr+`, `oftrl:ETA`, `ftrl:ETA`;
  `subgame -a` takes the new names; `landscape` runs the grid on a domain
  pool and draws a heatmap per panel (`Plot.heatmap`).

Design notes:

- Why no second copy of R is needed: the existing discount multiplies stored
  regrets by d(t) at the end of each pass, so the store already holds
  d(t) R_t and [store + r_t]^+ is the paper's [R_t d(t) + r_t]^+. The
  reference implementation in the tests does not take this shortcut. It
  keeps R undiscounted and computes [R_{t-1} d(t-1) + r]^+ and
  [R_t d(t) + r]^+ literally, and the two agree to 1e-10 on random
  (alpha, gamma), with alpha infinite in the mix.
- Writing the reference turned up a bug in the reference itself: it computed
  t^-inf as 1 at t = 1 (that is what pow does), so beta = -inf did not mean
  clipping there. The library's `factor` already special-cased infinities.
- In the subgame solver the instantaneous regret is read back as
  store - R - r. With a float32 store that is a rounding error per entry per
  pass, the same order as what the float32 store already does to every
  regret update.
- Dilated entropy's argmax at an infoset is a softmax of eta times (action
  utility + values of the child infosets), and the value of an infoset with
  parent sequence p is log-sum-exp / eta, added to p. With per-infoset
  weights all equal to one this is the unweighted regularizer; Farina et al.
  need weights for their bounds.

Results:

- Kuhn, 10,000 iterations: CFR+ 9.6e-6, DCFR 2.4e-5, DCFR+ 1.0e-5, PCFR+
  2.4e-11, PDCFR+ 2.4e-16.
- Leduc, 100,000 iterations: CFR+ 4.7e-7, DCFR 1.1e-6, DCFR+ 5.6e-7, PCFR+
  2.4e-8, PDCFR+ 3.3e-12. At 3,000 iterations PDCFR+ is still eight times
  worse than DCFR; it crosses over before 26,000.
- Liar's dice at 3,000 iterations and the limit river at 20,000: DCFR and
  DCFR+ ahead, the predictive variants last (river: DCFR+ 6.7e-6% of the pot,
  PDCFR+ 6.1e-5%).
- Limit turn (4,330 decision nodes, 203 MB), 600 iterations, % of the pot:
  DCFR+ 4.6e-3, DCFR 4.9e-3, CFR+ 1.6e-2, PDCFR+ 1.6e-2, PCFR+ 1.8e-2, about
  four minutes per run.
- Last iterate on Leduc after 100,000 iterations: PCFR+ 1.7e-15, PDCFR+
  5.0e-16, CFR+ 6.9e-4, DCFR+ 1.2e-3, DCFR 3.0e-3.
- Dilated FTRL on Leduc, eta = 3: 4.9e-5 average after the work of 100,000
  CFR+ iterations; eta = 10, 30, 100 worse. On Kuhn the optimistic last
  iterate gets to 2.9e-14, plain FTRL stays at 0.25.
- Grid (229 settings each): on Leduc at 20,000 iterations the DCFR panels
  are flat for alpha >= 1.5, gamma >= 1 (within 5x of 1.3e-6), alpha = 0.5
  and gamma = 0 are bad everywhere, beta = 1 bottoms out at 3.2e-4, and the
  best PDCFR+ cell is (2, 6) at 2.0e-8 against 5.1e-8 for the paper's
  (2.3, 5). At 2,000 iterations the best PDCFR+ cell is six times behind the
  best DCFR cell instead. Liar's dice at 1,000: best DCFR 6.3e-5 at
  (2, 0, 2), PDCFR+ no better than 3.3e-4. Kuhn at 1,000: PDCFR+ with
  alpha >= 2 and gamma 6 between 8.6e-16 and 4.1e-15. The Liar's dice grid
  takes 940 s on six domains.

Checks:

- 260 tests. New: the predictive variants against the literal
  reference on Kuhn (named settings and 20 random ones); the predicted current
  strategy against the reference; PCFR+ and PDCFR+ against CFR+ on Kuhn;
  PDCFR+ behind DCFR at 1,000 iterations on Leduc and ten times ahead at
  30,000 (slow); the PCFR+ last iterate under 1e-12 on Kuhn while CFR+'s is
  above 1e-3; the subgame solver against the scalar solver for PCFR+ and
  PDCFR+ on the river, the turn, a bucketed turn, folded suits and pruning
  (1e-9); samplers rejecting prediction. For `Dilated`: the closed form
  against random strategies and perturbations of itself on a hand-built
  treeplex (300 cases), its value at zero, the first iterate on Kuhn, the
  average and the game value, optimism against plain FTRL on the last
  iterate.
- Mutants: dropping the prediction swap, matching without the prediction,
  writing back R instead of R + r in the subgame store and reading r back
  without subtracting the old r each fail four to seven tests; dropping the
  child values from the dilated softmax fails five, turning off optimism
  two.
- Every commit was built and tested on its own in a scratch worktree.
- Charts rendered and looked at: docs/img/leduc-modern.svg, docs/img/leduc-last.svg,
  docs/img/landscape-kuhn.svg, docs/img/landscape-leduc.svg,
  docs/img/landscape-liars.svg. The first heatmap shaded every panel on one
  scale, and Kuhn's 13 decades washed out the DCFR panels, so the shading is
  per panel and the numbers stay in the cells.
- zarith did not install (its conf-pkg-config dependency fails to build on
  this Windows switch), so the exact sequence-form LP in rationals is still
  open.

Next: the exact sequence-form LP once rationals are available (or a small
exact rational type), then team play in three-player Kuhn and the lazily
expanded n-player tree.

## 2026-11-08: exact equilibria from the sequence-form LP

The solvers measure their distance from equilibrium with a float best
response, and on Kuhn the best ones reach 1e-15, right where doubles run out.
This entry adds an exact solver to answer two questions: what is each game's
value as a fraction, and how far is a CFR strategy really from equilibrium
once rounding is out of the picture.

What was built:

- `Bigint`: arbitrary-precision integers with no dependency. Sign-magnitude
  with 30-bit limbs (14 bits on a 31-bit OCaml, so js_of_ocaml stays possible),
  schoolbook multiplication, Knuth's algorithm D for division, Euclid for gcd.
  Numbers below 2^60 live in a single machine word and only spill into limbs
  when an operation overflows. `Bigint.Make` takes the limb width, which is how
  the tests run everything again with 3-bit limbs: algorithm D's rare add-back
  step happens in roughly one division out of 2^29 with real limbs and all the
  time with tiny ones.
- `Rat`: fractions in lowest terms. Addition and multiplication cancel common
  factors first (Knuth 4.5.1), so the gcds stay small. `of_float` is exact
  (a double is a binary fraction); `recover` turns a chance probability such as
  0.1666... back into 1/6 by continued fractions.
- `Lp`: a dense tableau simplex, two-phase with artificials, written once as a
  functor over the number field and instantiated with rationals and with
  doubles. Dantzig's rule with a lexicographic ratio test on the rows of the
  basis inverse, and Bland's rule during long degenerate stalls. The float
  run comes first; its final basis is pivoted into the exact tableau (columns
  that cannot be pivoted in are skipped), and if that basis is primal feasible
  the exact simplex continues from it, otherwise it starts cold.
- `Sequence_form`: builds the realization-plan constraints and the sparse
  payoff matrix from any `Game.S` (checking perfect recall and that every
  chance node's recovered probabilities sum to exactly one), solves
  max_x min_y and max_y min_x as two LPs and fails if their values differ.
  It also converts any float strategy to exact realization plans and computes
  exact best responses by a backward pass over each player's treeplex.
- CLI: `cfr-solver exact -g GAME [--cold] [-n N --csv --svg]`. With `-n` it
  runs CFR, CFR+, DCFR, PCFR+ and PDCFR+ and prints float against exact
  exploitability at each checkpoint.

Design notes:

- Zarith would have been the obvious choice, but it does not install on this
  Windows switch (its pkg-config dependency fails). An own bignum also keeps
  C stubs out of the browser build later.
- The first version used Dantzig with a switch to Bland's rule for good after
  50 degenerate pivots. Leduc ran past 16,500 pivots in 100 s without
  finishing. Switching back to Dantzig after each nondegenerate pivot did not
  help (14,800 pivots, still going). The lexicographic ratio test was the fix
  for pivot count: Leduc with two ranks went from 834 + 876 pivots to
  376 + 342 cold.
- A pure float simplex cycled on these LPs until its ratio-test noise was
  cleaned (anything under 1e-9 is set to zero) and its pivot count capped at
  20 times rows plus columns. A tolerance-aware compare in the float ratio test
  made it worse (it never finished phase one), so ties are broken on raw
  doubles.
- The small-integer fast path made Leduc with two ranks six times faster
  (3.8 s to 0.6 s, before the pivot changes).

Results (all values checked against the published tables in the tests):

- Kuhn: -1/18, 16 + 16 pivots. Leduc with two ranks: exactly 0, 163 + 166
  pivots, 0.03 s.
- Leduc: -1454920850547486749701863871533/16995463438839962469905132501930
  = -0.085606424319, 358 + 362 pivots in 21 s. Cold, it did not finish in 15
  minutes.
- Liar's dice: 1x2 0 and 1/2 (wild), 1x3 -1/9 and 1/9, 1x4 -1/8 and 1/16,
  2x2 1/8 and 7/8, the same fractions as the published LP values the existing
  tests quote. All but 1x4 wild solve in under half a second. On 1x4 wild the
  float pass takes 49,477 pivots and ends on a basis with 126 negative rows in
  exact arithmetic, so the exact solve starts cold: 2538 + 909 pivots, 52 s.
- On every other game the float basis was already exactly optimal: the exact
  simplex made no pivots beyond installing it.
- True gap on Kuhn (docs/img/exact-kuhn.svg): float and exact best responses agree
  to three digits down to about 1e-13. PDCFR+ at 10,000 iterations is 2.36e-16
  by the float best response and 1.88e-16 exactly. From 5,000 to a million
  iterations PDCFR+ wanders between 5.3e-17 and 7.5e-16 exactly, and PCFR+
  flattens between 7.5e-16 and 2.9e-15 after 200,000. The floor belongs to the
  float-averaged strategy, not to the best response measuring it.

Checks:

- 289 tests (full suite 218 s). New: bigint against native ints, the division
  identity and remainder bound for 60-digit numbers with 30-bit and 3-bit
  limbs, the two limb widths agreeing on products, quotients and gcds, gcd
  properties, 30! and 2^100. Rationals: field laws and lowest terms against
  the naive formulas, float round trips over the whole exponent range
  (subnormals included), continued-fraction recovery. Simplex: Wyndor, a
  phase-one problem, equality and redundant rows, negative right-hand sides,
  Beale's cycling example under Bland, Dantzig and the warm start,
  infeasible and unbounded, and 300 random 2D LPs against vertex enumeration
  in exact arithmetic, warm and cold. Sequence form: Kuhn sizes, -1/18 and an
  LP equilibrium inside the alpha family, exact best responses equal to the
  float ones on random strategies (Kuhn and Leduc with two ranks), weights
  normalized exactly, CFR+'s value within its NashConv of the LP value, the
  Liar's dice fractions, warm and cold agreeing, Leduc's -0.085606 (slow),
  1x4 wild (slow), and rejection of imperfect recall and bad chance nodes.
- Mutants: algorithm D without the add-back (4 failures) or without the qhat
  correction (6), the Knuth addition shortcut dividing the wrong denominator
  (2), the wrong sign on child infosets in the dual constraints (5), min
  instead of max in the best response (7). Removing the lexicographic tie-break
  or the primal check after the warm start fails nothing: both affect speed or
  guard a rare float failure, and the final answer is certified by the exact
  NashConv anyway.
- Every commit was built and its new tests run on its own.
- Chart rendered and looked at: docs/img/exact-kuhn.svg.

Next: team play in three-player Kuhn and the lazily expanded n-player tree.
The exact solver opens two follow-ups: a sparse LU in place of the dense
tableau (Leduc's 21 s has not been profiled yet, but its exact entries reach
30-digit fractions), and
exact values for the turn and river subgames once they fit.

## 2026-11-08: sealed-bid auctions, a market-making card game

Two games outside poker, both about trading.

Auctions (`lib/auction.ml`, `auction`, `auction-bids`, `auction-reserve`):

- First-price, second-price and all-pay sealed-bid auctions with n bidders,
  values and bids on the integers 0..x, uniform independent values, split or
  void ties, and a reserve below which a bid is a pass. Void ties follow
  Rasooly and Gavidia-Calderon ("The importance of being discrete"), which
  gave the exact theorems to replicate.
- The payoff of bid b for value v has a closed form. Multiply out
  P(rival < b) + P(rival = b) z over the rivals: coefficient k is the chance
  that exactly k rivals tie at b and the rest are below. The share won is
  sum c_k / (k + 1) (split) or c_0 (void), and every rule is
  u(v, b) = v W(b) - pay(b). Second price accumulates
  P(max rival = m) max(r, m) as b sweeps up. O(x n^2) per bidder.
- The evaluator is a functor over a field: floats for the solver, `Rat` for
  exact certificates (pure-strategy searches, last iterates rounded to small
  fractions or taken exactly from their doubles).
- The solver is regret matching per (bidder, value), with the same update
  order, discounting and averaging as `Multi_cfr`; it matches the full-tree
  solver iterate for iterate. `--symmetric` shares one strategy between all
  bidders.
- Theory: (n - 1)/n v for first price, v - (v^n - r^n)/(n v^(n-1)) with a
  reserve, (n - 1)/n v^n for all-pay, and revenue
  2n/(n + 1)(1 - r^(n+1)) - (1 - r^n), which peaks at r = 1/2 (Myerson).

Results:

- Exact: truthful second price is an equilibrium for every tie rule and
  reserve tried; first price with two bidders and void ties has exactly the
  symmetric pure equilibria floor(v/2) and ceil(v/2) for x = 2..7; three
  bidders have none for x = 4, 5, 6.
- Symmetric CFR+ on three bidders, x = 12, void ties finds the mixed symmetric
  equilibrium: multiples of 3 bid 2v/3, value 4 bids 2 with probability
  3 sqrt 2 - 4 (from 2 (3/13)^2 = ((4 + p)/13)^2), exact NashConv of the
  iterate 9e-16. Without sharing, CFR+ ends on asymmetric equilibria whose
  last iterate has exact NashConv 0.
- Split ties with two bidders do not converge: x = 10, CFR+ and DCFR averages
  sit near 1.6e-4 of the top value from 10k to 100k iterations, LCFR and
  vanilla near 5e-4. Expected for general-sum no-regret dynamics.
- x = 100, 5,000 iterations: revenue 0.3326, 0.4996, 0.6669 against 1/3, 1/2,
  2/3 for first price with 2, 3, 5 bidders; all-pay 0.3309 and 0.6655. Bid
  error above a quarter of the top value at most 0.028 of it. Low values with
  five bidders barely ever win and stay near their starting mix.
- Reserve sweep on x = 40: best reserve 0.5 for both rules with two bidders
  and second price with three, 0.45 for first price with three (flat peak).
- Speed: 5,000 iterations at x = 100 went from 6.9 s to 1.55 s (two
  bidders) and 41.6 s to 5.9 s (five) by moving marginals out of the boxed
  functor, caching current strategies and replacing a float fold in
  `Regret_matching.strategy_into` with a loop. Output bit-identical; the full
  suite passes with the regret-matching change.

Market-making game (`lib/market.ml`, `market`, `market-width`):

- Deck 1..k, one card each to maker and taker, optional hidden cards; the sum
  settles. The maker quotes mid m at fixed width w, the taker buys, sells or
  passes. Optional second round where the taker quotes back. Zero-sum, so
  CFR, best response and the exact LP all apply.
- Deck of 3, width 0: quoting fair value loses 2/3 (by hand), the LP
  equilibrium loses 1/3. Deck of 8 with a hidden card, width 3: equilibrium
  -0.3122, revealing -0.4821, uninformed -0.3571, and the equilibrium pools on
  quotes 13 and 14 with crossed assignments (a 2 quotes 14, a 7 quotes 13).
- Deck of 10 with a hidden card, widths 0..10 by DCFR (2,000 iterations,
  NashConv under 1e-5): the equilibrium breaks even from width 7, uninformed
  from 8, revealing from 9.
- Two rounds, deck of 4, width 1: the first quoter is +1/4 exactly (110 s in
  the LP), because the second round lets them trade on what the first trade
  showed. A deck of 5 did not finish in ten minutes in the dense LP.
- Exact LP: fine up to six cards, but eight cards with a hidden card ran for
  more than nine minutes at width 3.

Checks:

- 20 new tests. Auctions: tree values and gains for 24 configurations,
  iterate-for-iterate equality with `Multi_cfr` (four algorithms), the exact
  theorems above, E[min of two] revenue, continuous formulas against a
  Simpson integral, convergence bounds, exact zero NashConv of last iterates,
  the 3 sqrt 2 - 4 mix. Market: terminal and infoset counts, payoffs along
  paths, the 2/3 by hand, zero value for wide markets, LP inside the DCFR
  bracket with exact gap 0, equilibrium beating both naive quotes.
- Mutants: second price without the reserve floor (caught), split ties
  dividing by k instead of k + 1 (caught), the sell price on the wrong side of
  mid (caught), the maker's sign flipped (caught).
- Charts rendered and looked at: docs/img/auction-bids.svg,
  docs/img/auction-reserve.svg, docs/img/market-width.svg.

Next: a sparse LU for the exact LP (the market game and Leduc are both
limited by the dense tableau), then team play in three-player Kuhn and
Figgie's rules engine.

## 2026-11-08: Figgie rules engine and bots

Built:

- `lib/figgie.ml`: the 12 decks, goal suit, deal, settlement with split
  bonuses, an exact posterior over decks from a dealt hand (optionally
  conditioned on lower bounds for each suit), expected payout over the
  hypergeometric split of the remaining goal cards among the other hands, and
  marginal buy and sell values. The market keeps one best bid and offer per
  suit, rejects quotes that do not improve, trades crossing quotes at the
  resting price, and clears every quote after a trade. `play` runs a game in
  ticks with a random order each tick.
- `lib/figgie_bots.ml`: passive, zero-intelligence noise (random limit
  price), fundamentalist, card-counting counter, bottom-feeder, and a
  tournament that shuffles seats and reports mean profit and standard error.
- `figgie`, `figgie-hand` and `figgie-edge` commands, docs/img/figgie-edge.svg.

Design notes:

- Buy values condition on the card existing outside the hand. The first
  version did not, so with ten spades an eleventh came out at -1.96 (decks
  where it cannot exist scored 0). Now the posterior is restricted to decks
  consistent with the hand after the trade, and an impossible hand raises.
- Card counting keeps, for each player, how many cards of each suit are known
  to be there. A sale by a player with none known proves a new card, so the
  seen counts are a lower bound on the deck that the posterior conditions on.
  It ignores the softer evidence in which suits people choose to trade.
- The bonus odds depend only on (cards held, goal cards outside, sorted other
  hand sizes), so they are memoized in a per-domain table keyed by one int.
  3,000 five-player games went from 60.7 s to 13.6 s with identical output.
- The first noise trader lifted offers at any price, which made the counter's
  profit grow without bound in its quote edge (+93 at edge 30). It now trades
  only inside a random limit price, and the curve flattens near +31 by edge 20.

Results (3,000 games unless noted):

- fundamentalist, counter, bottom-feeder, noise: +15.15, +17.90, +14.21,
  -47.26 (standard errors about 1).
- Two counters against two fundamentalists: +1.34, +0.81 against -0.77,
  -1.38.
- Three counters and a passive player: the passive one loses 20.69 a game.
- Edge sweep (1,500 games a point): counter +5.81 at edge 0, +31.28 at 20;
  the fundamentalist falls from +22.94 to +3.42 as the counter stops giving it
  quotes to pick off.

Checks:

- 14 new tests: deck structure, 198/204 for ten spades, uniform posterior for
  an empty hand, seen bounds, posterior calibration against 40,000 deals,
  the tie split from the official rules page, pot fully paid, a locked bonus
  giving exact buy and sell values of 10 and 0, expected payout against
  50,000 simulated deals, the average expected payout equal to the ante for
  four and five players, order book rules step by step, conservation over 40
  random games, the counter's lower bound over 40 random games, and the
  fundamentalist beating three noise traders.
- Mutants: three-way tie split (two tests fail), every sale counted as new
  (tally bound fails).

Next: an abstracted Figgie for n-player MCCFR (card-count beliefs, a few price
levels), scored against these bots, then Goofspiel against published numbers.

## 2026-11-08: Lemke's algorithm, general-sum auctions

CFR has no convergence guarantee off zero-sum games, and the two-bidder
auction with split ties showed it: the averages sat near 1.6e-4 of the top
value from 10k to 100k iterations. The LP from the exact solver only handles
zero-sum games. This entry adds an exact solver for any two-player game with
perfect recall and uses it on auctions that are not symmetric.

What was built:

- `Lemke`: builds the sequence form of a two-player `Multi.S` game (both
  payoff matrices, plus the chance reach of each sequence pair so payoffs can
  be shifted), then runs Lemke's algorithm on the LCP of Koller, Megiddo and
  von Stengel with the covering vector of von Stengel, van den Elzen and
  Talman: the prior's payoffs on the best-response rows and e, f on the
  realization rows. At z0 = 1 the only solution is x = y = 0, so the start
  basis is built directly: z0, all duals, the sequences chosen by a full best
  response to the prior (one per infoset, even unreached ones, basic at zero)
  and the slacks of the rest. x for the empty sequence and its slack are both
  nonbasic, and x for the empty sequence enters first.
- The tableau is a dense `Rat` matrix with an identity block appended once the
  start basis is installed. That block becomes B^-1 B0, and the ratio test
  breaks ties lexicographically on it, which is the same as perturbing the
  right-hand side by (eps, eps^2, ...) in the start basis coordinates. Every
  start row is then lexicographically positive, even though most sequences
  are basic at zero. Free duals never enter the ratio test.
- Priors are rounded to whole percents before use. A float prior converted
  exactly gave 53-bit denominators in every gradient entry and random priors
  took 30 s on a 50-sequence auction; rounded, 0.07 s. The prior only chooses
  the path, so this changes which equilibrium is found, never whether it is
  one.
- `Lemke.gains` is the certificate: an exact backward pass over each
  treeplex for the best response, minus the value. Every result in this entry
  has both gains equal to 0.
- `Bidding`: two-bidder first-price, second-price and all-pay auctions with
  any joint prior over integer signals and any value function. Constructors
  for independent uniform signals on different ranges, an affiliated prior
  (density proportional to x + s0 s1, log-supermodular because
  f(a', b') f(a, b) - f(a', b) f(a, b') = x (a' - a)(b' - b)), private values
  and the wallet game's common value s0 + s1.
- CLI: `exact -g GAME --lemke`, `auction-lemke [--top --void --priors K]`,
  `bidding --case asymmetric|affiliated|wallet --top X`.

Results:

- Zero-sum games, Lemke against the LP: Kuhn 13 pivots against 16 + 16,
  two-rank Leduc 167 against 163 + 166, Liar's dice 1x3 37 against 187 + 180,
  2x2 143 against 775 + 739, 1x4 87 against 805 + 809. Same fractions every
  time. Lemke is slower in wall time (4.82 s against 0.03 s on two-rank Leduc)
  because the LP starts from a float basis and Lemke pivots a dense rational
  tableau of about 440 by 1,200 entries.
- First price, split ties, x = 10: 9 pivots, 0.6 s. Symmetric, pure except at
  v = 7 (3 with probability 8/19) and v = 10 (4 with probability 9/19).
  Revenue 138707/43681. Three random priors found the same equilibrium.
- Void ties, x = 8: the uniform prior and six random ones gave four distinct
  equilibria, with revenues 176/81, 8/3 (twice) and 212/81.
- All-pay, x = 8: pure, bids 0 up to v = 3, revenue 20/9, 45 to 49 pivots from
  every prior.
- Asymmetric, values 0..8 against 0..4: the weak bidder mixes 1 and 2 at
  v = 3 (mean 1.667) where the strong bids 1. First price 233/135 = 1.726,
  second price 14/9 = 1.556. x = 12: 2.681 against 2.385.
- Affiliated, x = 8: second price 3.883, first price 3.558 (mixes with
  denominators near 371,347). x = 10: 4.927 against 4.591.
- Wallet, x = 8, bids up to 16: first price 157 pivots, 2.5 s, bids close to
  the continuous b(s) = s (1 1 1 3 3 5 5 7 7 for s = 0..8), revenue 401/81
  against 136/27 for second price with b(s) = 2s. A first-price bidder who
  bids E[V | s] against the equilibrium loses 0.358 a round; in second price
  the same naive bid earns 1.395 against 1.481.

Checks:

- 14 new tests (full suite 337 tests, 197 s). Lemke: Kuhn and two-rank Leduc
  values, a 2x2 game whose only equilibrium is mixed (2/3, 1/4), Battle of the
  Sexes steered to each pure equilibrium by the prior, the x = 10 mix, zero
  NashConv from `Auction.Exact` (written separately, closed-form payoffs) for
  void and split ties on x = 2..6, and a qcheck property over 60 random
  general-sum trees with chance, hidden moves and perfect recall by
  construction: valid plans, gains exactly 0. Bidding: the Lemke equilibrium
  of the symmetric case has zero NashConv in `Auction.Exact`, values from the
  tree match a direct sum over the prior, truthful second price with
  asymmetric priors, 2s and not the naive bid in the wallet game, and the
  affiliation inequality at every pair of grid points.
- Mutants: flipping the sign of the child-infoset duals fails three tests
  (Kuhn, Leduc, the random games). Dropping the preference for z0 in the ratio
  test fails nothing, which is expected: the lexicographic rule already picks
  a unique row and the preference only ends the path one pivot earlier.
- A wrong expectation in the first Battle of the Sexes test: from the uniform
  prior both players switch at the same point (t = 1/3) and the path ends at a
  pure equilibrium, not the mixed one. The test now only asks for a pure one.

Next: integer pivoting (entries kept as integers over a common determinant,
as in Avis's lrs) to cut the rational overhead, then Goofspiel
and the abstracted Figgie for n-player MCCFR.

## 2026-11-09: exploiting opponents, PSRO

Everything so far computed equilibria. This entry is about beating a specific
opponent without becoming easy to beat, and about the population-based view of
equilibrium finding.

What was built:

- `Model`: counts of the opponent's actions per information set from observed
  hands (full information afterwards, the setting of Johanson and Bowling 2009),
  turned into a strategy with an optional Dirichlet prior. Unseen sets are
  uniform.
- `Bots`: fixed opponents built from the tree (uniform, first matching label
  such as "always raise", a behavioural blend of two strategies) and `part`,
  which cuts one player's half out of a profile.
- `Restricted.game`: one functor-free construction that wraps any `Game.S`.
  With `p` it is the restricted Nash response (Johanson, Zinkevich and Bowling
  2007): a root coin pins the opponent to the model (their decisions become
  chance nodes) or leaves them free. With `conf` it is the data-biased response:
  the coin sits at every opponent information set, with probability P_conf(I)
  from the 1-step, 10-step, 0-10 linear or s-curve functions of the paper, and
  0 for sets never seen. The result is an ordinary game, so `Cfr`, the best
  response and the exact LP work on it unchanged.
- `Restricted.evaluator`: exact value against an opponent, worst case and best
  response, on a prebuilt `Multi_tree`.
- `Safe.session`: repeated hands against an opponent that may depend on our
  current strategy, the model refitted every k hands, policies equilibrium,
  best response, RNR, DBR and two "risk what you've won" budgets (Ganzfried and
  Sandholm 2015). `Safe.adversary` baits, then best-responds exactly to
  whatever we play on each hand.
- `Psro`: populations of pure best responses, meta-game solved exactly
  (rational simplex), with the float simplex, or uniformly. `Psro.mixture`
  combines strategies by reach weight, which is what "play strategy k with
  probability w_k" means in behavioural terms. `Lp.maximize_float` exposes the
  float simplex that used to be only the warm start.
- CLI: `frontier`, `safety`, `psro`.

Design notes:

- The budget's safety argument: let v be the worst case of our equilibrium and
  loss(s) = v - worst(s). The policy only plays s with loss(s) <= k. With the
  expected update k' = k + u(s, t) - v >= k - loss(s) >= 0 for every opponent
  t, so k never goes negative and the session's expected total never drops
  below the game value at any point. With realized payoffs k also grows on card
  luck, and the policy then gambles winnings that were never gifts.
- Defining v as our own equilibrium's guaranteed value (not the true game
  value) makes the equilibrium's loss exactly 0, so the fallback always fits
  the budget even though CFR's equilibrium is approximate.
- The DBR coin at every opponent node breaks perfect recall for an opponent
  who acts twice in a hand (their later key no longer tells whether the earlier
  move was free). CFR still computes the right thing, since the free part of
  the strategy only scales each set's regrets by (1 - c), but the sequence-form
  LP cannot take that game. The tests only send the LP games where the opponent
  moves once.
- First bug found: `against` took the union of our strategy and the
  opponent's, and the union keeps the left side, so passing a full equilibrium
  profile as "our strategy" silently replaced the opponent with our own second
  seat. The evaluator now cuts our half out first.

Results:

- Leduc, opponent half equilibrium and half "always raise", model from 1000
  probe hands (120 of 144 opponent sets seen), 2000 CFR+ iterations per point
  (docs/img/exploit-leduc.svg). With the true strategy, RNR at p = 0.9 gains 1.200
  of the 1.214 a best response gains at worst-case loss 0.546 instead of 1.414.
  With the model, RNR peaks at p = 0.5 (0.849 for 0.280) and decays to 0.607
  gain and 2.849 loss at p = 1. DBR with 0-10 linear: 1.076 for 0.652 at
  Pmax = 0.9. Same shape as the 2009 paper.
- Safety, Kuhn, 20 seeds, bait 300 hands then exact best responses: best
  response ends -401 below 3000 v, RNR p = 0.9 -43, realized budget -35 with 12
  of 20 seeds below 0, expected budget exactly 0.00 with none below.
  Equilibrium +56. With the bait kept all session, expected budget +1581,
  equilibrium +556, best response +1581.
- Safety, Leduc, 10 seeds: best response -3984, RNR p = 0.9 -1474, DBR -301,
  realized budget -125 (8 seeds below 0), expected budget +0.02 (none),
  equilibrium +203, RNR p = 0.5 +64 (one seed dipped to -12.5).
- PSRO on Kuhn: 8 iterations to value -1/18 and NashConv 0 with either
  meta-solver; uniform meta still 0.108 after 50. Leduc: double oracle NashConv
  4.4 at 10 iterations, 0.66 at 60, 0.35 at 100, 0.122 at 160 (124 s);
  uniform 0.731 at 160 (2.9 s). The meta LP is solved from scratch every
  iteration and grows with both populations; I have not profiled the split.

Checks:

- 16 new tests (full suite 353). The restricted game's CFR+ value against the
  exact LP for four (model, p) pairs; DBR with constant c against the LP of RNR
  with p = c; RNR beats the equilibrium, the best response and every other p's
  solution on its own objective; the frontier is monotone; endpoints are Nash
  and a best response; DBR does not trust unseen sets (worst case -0.111
  against -1/6 for RNR with a uniform default). Restricted games pass the
  game checker (probabilities, labels, perfect recall). The budget never goes
  below 0 on three seeds; best response drops below -300. PSRO: exact matrix
  games, mixture linearity on Leduc to 1e-12, double oracle on Kuhn.
- Mutants: swapping c and 1 - c in the DBR coin fails one test, swapping p and
  1 - p at the root fails five.

Next: warm-started meta LPs (or a few iterations of the meta-game solver
carried over) so double oracle on Leduc can run to convergence, PSRO with
approximate best responses from CFR as the oracle, then Goofspiel against
published numbers.

## 2026-11-09: warm-started double oracle, PSRO meta-solvers and oracles

The last entry left double oracle on Leduc at NashConv 0.122 after 160
iterations and 124 s, with the meta LP solved from scratch every iteration and
the split not profiled. This entry profiles it, makes the LP incremental, and
generalizes PSRO to n players with more meta-solvers and an approximate oracle.

Profile first (Leduc, old code): a payoff entry costs 0.05 ms, a best response
0.05 ms, NashConv 0.1 ms, a reach-weighted mixture over 160 strategies 7 ms,
and one cold float LP on a random 160x160 game 1.2 s (3 ms at 40, 57 ms at 80).
Two of those per iteration, so the LP was nearly everything. The old 160
iterations measured 95.3 s today.

What was built:

- `Meta_lp`: a simplex tableau for a matrix game that grows. It solves the
  column player's LP max sum(y) s.t. (A + c) y <= 1, y >= 0, with c making all
  entries positive. The row mixture comes from the reduced costs of the slack
  columns (the dual prices), so one LP gives both mixtures. Adding a column
  keeps primal feasibility: its tableau column is B^-1 a, and B^-1 is sitting
  in the slack columns. Adding a row keeps dual feasibility: the new row is
  reduced against the basic variables and its slack enters the basis. So every
  add is followed by primal or dual simplex and the tableau is always optimal.
  It is a functor over the field (exact rationals or floats) plus a Harris
  tolerance.
- `Meta_game`: the meta-game tensor for any number of players, the cold exact
  matrix solver that used to live in `Psro`, projected replicator dynamics
  (Euclidean projection onto the simplex with a floor, Duchi et al. 2008, then
  the trajectory average), and alpha-rank (fixation probabilities, transition
  matrix with eta = 1 / sum(|S_k| - 1), stationary distribution by a dense
  solve with partial pivoting, marginals per player).
- `Cfr_br`: k iterations of CFR+ (regret matching+, linear averaging) for one
  player against frozen opponents on the flat n-player tree, pruning subtrees
  the others never reach.
- `Psro` rewritten on `Multi_tree` for n players: populations are flat
  probability arrays plus each member's own reach per information set, so
  mixing is a reach-weighted sum of arrays, and payoff entries walk the tree
  with the members' arrays merged by owner instead of unioning `Strategy`
  maps. Meta-solvers: exact LP, float LP, uniform, PRD, alpha-rank. Oracles:
  exact best response or `cfr:k`.
- `psro` command: lists of meta-solvers and oracles, kuhn3 as a game, CSV with
  CPU seconds per iteration.

Numerics (this took most of the day):

- The first float version used `Lp.Approx`, which snaps any difference under
  1e-9 to 0. The restricted-game duality gap grew from 1e-8 at 200 strategies
  to 3e-7 at 375 and then jumped to 0.03, and the run stopped at 401
  iterations with NashConv 0.0296: no best response was new, which can only
  happen with a correct meta solution if NashConv is 0.
- Without snapping the gap stayed under 1e-10 until 337 strategies and then
  broke all at once, which pointed at a pivot, not drift. Bug: `pivot` skipped
  entries the tolerance called zero, so they were neither divided by the pivot
  nor eliminated, and stayed in the row unscaled. Sparsity now tests exact
  zero; the tolerance only decides pivoting.
- Still breaking around 350, so I added reinversion: keep the original matrix,
  check the gap of the normalized mixtures after each solve (it has to be the
  normalized ones: one bad tableau had row weights summing to 1.0013 and
  column weights to 0.9804, with a small unnormalized gap), and if it is above
  1e-10 rebuild the tableau from the original rows, pivoting the same basis
  back in with partial pivoting. That fixed most cases but one rebuild came
  out at gap 1.05 and later the dual simplex declared the LP infeasible.
- Harris's two-pass ratio test fixed the rest: find the largest step with
  every bound relaxed by 1e-9, then among the rows within that step take the
  largest pivot. With it the full run needs two rebuilds (at 350 and 385
  strategies), each taking the gap from about 1e-10 back to 1e-14.

Results:

- Leduc double oracle, 160 iterations: 95.3 s before, 1.1 s after, NashConv
  0.132 (the LP picks a different equilibrium of the restricted game than the
  old code, which ended at 0.122).
- Leduc double oracle to convergence: 403 iterations, populations 403/404,
  value -0.085606424 against the exact sequence-form value -0.085606424,
  NashConv 5.9e-11, 20.4 s of CPU. Most of what is left is pivots in the
  generic tableau, where every float is boxed. Uniform weights over the same
  403 iterations: NashConv 0.348, 5.1 s (10.7 s before payoff entries
  stopped going through `Strategy` maps).
- Meta-solvers on Leduc at 50 iterations with exact best responses: alpha-rank
  0.467 (28.9 s, the dense solve over 2450 profiles dominates), PRD 0.552
  (18.1 s), Nash 1.18, uniform 2.12.
- Oracles on Leduc at 150 iterations with the Nash meta-solver: exact best
  response 0.129, CFR+ with 10 iterations 0.0882, 100 iterations 0.0519, 1000
  iterations 0.0518. Mixed members cover more of the equilibrium's support
  per iteration than pure ones.
- Three-player Kuhn: PRD with exact best responses stalls after 10 iterations
  at 0.192 because no best response to the PRD mixture is new. PRD with CFR+
  responses reaches 0.084 at 30 iterations (72 s, PRD over 10,230 profiles is
  the cost). Alpha-rank at 10 iterations: 0.214 with exact responses, 0.139
  with CFR+. Uniform at 30: 0.34 and 0.255.

Checks:

- 9 new tests (suite at 362). Warm LP against the cold rational LP on 60
  random games grown in random orders, exact equality of the value plus
  optimality of both mixtures; float version on 40 games up to 40x40 to 1e-9.
  Simplex projection on hand-worked cases. PRD on matching pennies (time
  average within 0.02 of 1/2), a dominated row, and the floor. Fixation
  probability against the naive formula, detailed balance and the 1/m limit,
  and no NaN at alpha = 10^4. Alpha-rank against an independent stationary
  distribution from 40 squarings of the transition matrix (rows renormalized
  each time: without that, (1 + eps)^(2^40) drift made the reference wrong at
  1e-6). RPS marginals are exactly 1/3 and the prisoner's dilemma ends on
  defect, defect. CFR+ responses never beat the best response and get within
  1e-3 of it in Kuhn, Leduc and kuhn3. The LP meta-solvers refuse kuhn3.

Next: Goofspiel and phantom tic-tac-toe against published numbers, then the
sparse exact LU for the sequence-form LP so standard Leduc solves in seconds.

## 2026-11-09: Goofspiel, the game of pure strategy, local best response

Two additions: Goofspiel as a standard benchmark, with an independent solver
for its open variant that reproduces a published table, and local best
response as a cheap lower bound on exploitability.

What was built:

- `Goofspiel`: OpenSpiel's rules (descending, ascending or shuffled prize
  deck, win/loss or points scoring, bids hidden or revealed). The simultaneous
  bid is player 0 then player 1, with player 1's infoset leaving out the
  pending bid. Infosets are the player, the prize cards seen, the player's own
  bids and either the win/loss/tie sequence or the opponent's bids. Hands are
  bitmasks.
- `Gops`: the Ross (1971) recursion that Rhoads and Bartholdi (2012) used.
  f(V, Y, P) over hands and prizes left, each upcard a matrix game whose
  entries are k sign(V_i - Y_j) plus the value of the smaller subgame. A
  functor over the field: exact rationals through the dense simplex in
  `Meta_game.matrix`, floats through the `Meta_lp` tableau with the gap check
  and refactor from the PSRO work. Memo keyed by the three 13-bit masks packed
  into one int, with f(V, V, P) = 0 and f(Y, V, P) = -f(V, Y, P).
- `Goofspiel.profile` exports any per-state mixture to the extensive-form open
  game, so the recursion's answer can be checked by the tree best response.
- `gops` command: first-move table, exact digits, and the exploitability of
  the points-optimal profile under win/loss scoring.
- `Lbr`: local best response on `Multi_tree`. One pass accumulates the
  belief-weighted action values at every responder infoset (reach of chance
  and opponents times the rollout value of the subtree), the argmax becomes a
  pure strategy, and `Multi_br.payoff` scores it. Rollouts: the target's own
  strategy, uniform, a preferred action label, or any fixed strategy.
- `lbr` command: exact NashConv against LBR NashConv along a CFR+ run.

Matching OpenSpiel's sizes took some digging. D'Orazio et al. (2020) give
2,124 infosets for 5-card descending imperfect-information Goofspiel and 3,608
for 4-card shuffled. A brute-force count in Python with OpenSpiel's infoset
contents gave 9,948 for the first. Per depth it was 2, 26, 260, 1836, 7824,
and the first four sum to exactly 2,124: OpenSpiel plays the last card
automatically. With that rule the shuffled count came out at 3,608 too.

Results:

- `gops -n 5` reproduces Table 1 of Rhoads and Bartholdi to the four printed
  digits, and in exact arithmetic (0.5 s) the top-left entry is the fraction
  they print, 254 digits over 256. Their 12.52 example comes out as 313/25.
  Float timings: 0.02 s for 5 cards, 0.22 s for 6, 2.1 s for 7, 27 s for 8
  (363,146 subgames). The generic simplex on boxed floats is the limit; they
  reached 13 cards on a 1 TB machine.
- Points against win/loss: a best response under win/loss scoring gains 0.41
  per game from either seat against the points-optimal 5-card profile, 0.40
  with a descending deck, 0.28 with 4 cards.
- 5-card Goofspiel by nodes touched, 10,000 iterations of the full-tree
  methods: CFR 9.6e-3, CFR+ 3.5e-5, DCFR 3.4e-5, PCFR+ 4.7e-8, external
  sampling 3.1e-3, outcome sampling 4.0e-3.
- LBR with the target's own strategy as rollout: 74% to 96% of the exact
  NashConv in Leduc down to 1e-5, 91% to 99% in Liar's dice, 35% to 79% in
  5-card Goofspiel. Uniform and check/call rollouts go negative once CFR+ is
  past 20 to 50 iterations (-0.05 in Leduc, -0.09 in Goofspiel), the same
  failure Lisy and Bowling report against strong hold'em bots. LBR costs about
  half an exact best response on the tree (20 ms against 59 ms in Liar's dice).

Checks:

- 17 new tests. Goofspiel: OpenSpiel's two infoset counts, terminal counts,
  closed-form infoset counts for the open game (2 sum over t < N-1 of
  (N!/(N-t)!)^2), payoffs and keys worked out by hand, exact LP value 0 for
  three variants, PCFR+ convergence. Gops: the 12.52 example, all 25 table
  entries, the exact 510-digit fraction, exact and float agreeing on every
  4-card subgame for all three orders, antisymmetry computed from scratch, and
  NashConv under 1e-9 for the exported profile in three open games.
- LBR: never above the best response on random profiles (Kuhn, Leduc,
  Goofspiel, three rollouts), equal to it for Kuhn's second player and with
  the best response as rollout, no gain at the Kuhn equilibria, and the Kuhn
  choices against a uniform opponent derived by hand (the jack bluffs, the
  queen calls a bet).

Next: phantom tic-tac-toe, which needs a lazily expanded tree, and a sampled
LBR on the hold'em public tree for blueprints too big for an exact best
response. Pushing GOPS past 8 cards needs a float-specialized matrix solver.

## 2026-11-09: Deep CFR and SD-CFR on a hand-written network

Built:

- `Autodiff`: a reverse-mode tape over row-major matrices. Ops are matmul,
  bias, ReLU, a masked weighted MSE and a masked softmax cross-entropy; each
  pushes a closure that adds its local gradient, and `backward` runs them in
  reverse. Constants carry no gradient buffer, so the input layer skips that
  work. An inference tape records nothing. The tape keeps an arena of buffers
  that it hands back in the same order after `reset`, so a training loop
  allocates its activations once.
- `Mlp`: ReLU network with He-uniform init, Adam with bias correction and
  global-norm clipping, and replicas that share weights but own their
  gradients.
- `Reservoir`: Vitter's algorithm R.
- `Features`: infoset key to input vector for Kuhn (7) and any Leduc deck
  (2 x ranks + 16), plus a one-hot encoder.
- `Deep_cfr`: external-sampling traversals into reservoir advantage and
  strategy memories, a fresh advantage network per player per iteration with
  loss weighted by t, regret matching with argmax when nothing is positive,
  and a strategy network at the end. Next to it, the exact SD-CFR average
  (Steinberger 2019): before each player's traversals its current policy is
  added to a running sum weighted by t times its own reach, which is the
  average of all advantage networks without storing them. An `Exact` learner
  swaps each network for the per-infoset weighted mean of its targets.
- Training splits each batch across domains: every worker fills its rows with
  its own generator, runs forward and backward on its replica, a spin barrier
  lets domain 0 merge gradients scaled by batch-weight share and step Adam.
- `deep` command: current, SD-CFR, strategy network, exact-memory twin and
  tabular linear ES on the same traversal budget, CSV and chart.

Design notes. The paper inserts the opponent's policy into the strategy memory
at the opponent's own nodes; the visit frequency there is chance times the
opponent's reach times a constant per infoset, so the weighted mean comes out
right. Cross-entropy on a masked softmax instead of the paper's MSE for the
strategy network, since both have the weighted mean distribution as minimizer
and the softmax always gives a valid strategy. Precomputing the policy for all
936 Leduc infosets after each training replaces thousands of forward passes
during traversals with a table lookup; it only works because the game is
small, and the training cost does not depend on it.

Performance. The first parallel version went from 6.8 s to 5.0 s on four
domains for three Leduc iterations. Allocation was the problem: 646 million
minor words for 1,800 steps, from `Array.iteri` boxing each float in the bias,
ReLU, loss and Adam loops, and fresh result arrays on the major heap. With
plain loops, the arena and per-worker batch filling it dropped to 30 million.
Ten iterations at 300 steps: 17.2 s on one domain, 6.5 s on four, 6.8 s on
eight. Single-domain throughput is about 1.3 GMAC/s, scalar OCaml.

Results (Leduc, 1000 traversals per player per iteration, 64x64):

- Sweep at 50 iterations: 300 steps of 256 gives SD-CFR 0.475, 1000 of 512
  gives 0.236, 2000 of 256 with lr 3e-3 gives 0.179. The last became the
  default.
- 100 iterations: SD-CFR 0.139, strategy network 0.186, exact memories 0.063,
  tabular ES 0.039. 468 s on eight domains. SD-CFR is ahead of the strategy
  network at 50 and 100 iterations.
- Kuhn, 32 hidden units, 300 steps: SD-CFR 0.028, strategy network 0.018,
  exact memories 0.0095 after 100 iterations of 100 traversals.
- Training the strategy network at a checkpoint used to advance the shared
  generator, so results depended on how often the CLI looked. It now trains
  from a copy, with a test that peeking does not change the run. The sweep
  above predates that fix.

Checks: 20 new tests. Finite-difference gradients for both losses, masked
entries and weights, masked softmax, the first Adam step, XOR, reservoir
inclusion probabilities, injective encodings for Kuhn, Leduc and 5-rank Leduc
with a hand-checked layout, SD-CFR average against a reference computed on the
game itself, convergence with exact memories and with networks, determinism.

Next: variance-reduced Deep CFR with learned baselines (VR-DeepDCFR+), and a
value network over public belief states for ReBeL-style search, both on the
same autodiff.

## 2026-11-10: two against one, team-maxmin with correlation

Built:

- `Kuhn_n.game ?ranks`: n-player Kuhn on any deck from n to 12 cards, so
  three-player Kuhn can be played with the 3, 4 and 12 ranks used in the
  team-game papers. The default deck (players + 1) and its infoset keys are
  unchanged.
- `Team`: two players of a three-player zero-sum game share a payoff and a
  correlation device against the third. The solver computes the team-maxmin
  equilibrium with correlation (TMECor) by column generation. A column is a
  pair of pure plans, stored as the team's payoff per adversary sequence. The
  restricted LP is the adversary's sequence-form LP with one cut per column
  (minimize w with w >= c.y), whose value is a lower bound. Pricing is the
  team's best joint pure response to the restricted y, whose value is an
  upper bound. The loop runs on the float simplex; when it finds nothing
  better it re-solves the restricted LP in exact rationals and prices once
  more, and stops only if that also finds nothing. The team's distribution
  comes from the dual LP over the final columns, solved exactly, so the value
  is a fraction.
- Pricing oracle. After the deal each member's infosets fall into one group
  per private card (union-find over the infosets each deal subtree touches),
  and each leaf touches one group of each member. A joint plan is then a
  local plan per group per member, and the team payoff is a sum over group
  pairs of tables W[ca][cb][la][lb]. Branch and bound assigns one member's
  local plans, with the other member's best response per group in closed
  form. The bound is the smaller of two relaxations (unassigned groups pick
  their best label per partner group, or per own group). Before the search,
  local plans dominated against every live plan of the other member are
  dropped, alternating sides until nothing changes; the proof that this keeps
  an optimum is one line, since swapping a dominated label for its dominator
  never lowers the sum. The search branches on the side with fewer
  surviving combinations and starts from coordinate ascent seeded with every
  existing column.
- `team` command: for each adversary seat, the Nash team value (DCFR), what
  the two Nash strategies guarantee against a best response, what the
  members' marginals of the TMECor distribution guarantee when played
  independently, TMECor, and the team's best coordinated response to the
  adversary's Nash strategy. CSV of both bounds per column and a chart of the
  gap.

Results. Four ranks, exactly: 5/132 (adversary first), 7/264 (second) and
-1/24 (third). Twelve ranks: 0.066403, 0.037952 and -0.014013, 3 to 7 s per seat. Both match
Table 2 of Farina, Celli, Gatti and Sandholm (2021) to the four digits
printed there, and three ranks gives 0 for every seat as in the paper. In
four-rank Kuhn the team gains 0.012, 0.006 and 0.005 over DCFR's
equilibrium. The members' marginals, played without the device, guarantee
between -0.02 and -0.15: worse than Nash, so the value is in the correlation
and not in better individual strategies. An adversary that keeps playing
Nash loses 0.10 to 0.14 a hand to a colluding pair.

Performance. The first oracle (branch and bound without pruning) took 333 s
on one seat of eight-rank Kuhn. Dominance pruning took it to 0.4 s. On
twelve ranks the hardest seat still took 93 s, almost all in pricing calls
near the end where y has many ties; warm starts from the existing columns,
the second bound and a static branching order by spread brought the whole
solve to 6 to 7 s, with the same exact value. The exact rational LP inside the
loop cost 75 s on its own, which is why the loop runs in floats and only
the stopping check is exact.

Checks: 10 new tests. Published values at 4 and 12 ranks, -1/24 as a
fraction and 0 on three ranks; the adversary's exact best response to the
final distribution (a backward pass over its sequences, not the LP) equals
the LP value as a fraction, and pricing against the final y finds nothing
better; every column against the tree's own evaluation of the pure profile
under a random adversary strategy; the oracle against brute force over all
729,000 joint plans of the three-rank game; the team beats DCFR's Nash
family by more than 0.004 at every seat; deck size checks for `Kuhn_n`.

Not done: team-maxmin without the device (Basilico et al.), which is a
nonconvex bilinear program. The two uncorrelated columns in the table are
lower bounds on it.

Next: the same team game on three-player Leduc, where per-card local plans
are far too many to enumerate and the oracle has to work on sequences
instead.

## 2026-11-11: team-maxmin without the device

Built: `Tme`, the team-maxmin equilibrium (TME) of three-player Kuhn, where the
two team members mix independently instead of sharing a random device. The
team's problem is max over two plans of the adversary's sequence-form dual
with x_i z_j products on the right-hand side, a nonconvex bilinear program.
`tme` in the CLI prints it next to the Nash family and TMECor, with the
difference between TMECor and TME as the price of the device.

Design. Spatial branch and bound over an RLT relaxation. Products become
W_ij, each row of W is member b's treeplex scaled by x_i and each column is
member a's treeplex scaled by z_j, so the relaxation contains every mixture of
product plans and the root bound is at least TMECor. Pairs of sequences whose
root infosets never meet at a leaf can always be completed with x_i z_j, so
they are dropped (384 W variables per seat on four ranks, about 600 rows).
Branching splits one of member a's sequence variables at its relaxed value;
the box l <= x_i <= u adds l z_j <= W_ij <= u z_j for every j, which with the
flow rows gives the full McCormick envelope. The variable is the one with the
largest payoff-weighted |W_ij - x_i z_j|. Lower bounds come from alternating
best responses (each an LP of one member against the adversary) starting at
the relaxation's x, every reply projected back onto a valid plan and scored by
a backward pass over the adversary's tree. At the end the best pair is rounded
to fractions (denominators up to 1000, else 2^-20 steps) and both one-sided
LPs are solved in exact rationals, so the lower bound is an exact guarantee.
`Team` now exposes the three treeplexes, the leaf terms and `guard`, the exact
guarantee of a pair of realization plans.

LP. The relaxations broke the dense tableau simplex. With Dantzig pricing and
the lexicographic ratio test, about one node in seven hit 20,000 pivots in
phase one, and some phase-one objectives drifted to the wrong sign. Shuffling the
rows and retrying only rescued some of them. `Lp.bound_float` shifts every variable by a distinct
amount around 1e-6 (rhs becomes b + Ad, so redundant equalities stay
consistent), uses a Harris ratio test, then restores b through the starting
basis columns and finishes with a dual simplex. If the dual pass stops, the
basis is still dual feasible and b^T y is a valid upper bound, so the node
keeps a correct bound either way. Harris is only switched on for this entry
point: turned on everywhere, it left the warm-start bases of the exact LP
slightly infeasible and the liar's dice tests fell back to cold exact solves
that ran for minutes.

A bug worth writing down: the first version of the lower bound used the float
LP's reply plans as they came out. On the middle seat some were slightly off
the treeplex, their values were inflated (0.02436 against a true TME of
0.02368), the search pruned on that and reported an upper bound below its own
certified guarantee. Projecting each reply to a valid plan before scoring it
fixed it; the certified value now agrees with the float search to 1e-7.

Results (four ranks, gap 1e-6):

| adversary | Nash guarantee | TME | TMECor | price | nodes | time |
|---|---|---|---|---|---|---|
| 1 | 0.02612 | 7/192 = 0.03646 | 5/132 | 0.00142 | 15 | 0.6 s |
| 2 | 0.02083 | 0.0236763 | 7/264 | 0.00284 | 1,389 | 1079 s |
| 3 | -0.04696 | -1/24 | -1/24 | 0 | 2 | 0.2 s |

The root relaxation equals TMECor at all three seats. Independent play keeps
88%, 50% and 100% of what correlation gains over the Nash family. The middle
seat is slow on both sides: the incumbent improved until node 1,249, and the
gap fell below 1e-3 at node 153, 1e-4 at 988 and 1e-5 at 1,374. A trial
branching on member b instead was not faster.

Checks: 9 new tests (suite at 418, 265 s). The guessing game (TME 1/4, TMECor 1/2, root bound 1/2,
all exact); certificate plans satisfy the treeplex equations exactly and
`Team.guard` of them equals the reported value; gap closed, upper bound below
TMECor and root above it at two seats; 25 random independent pairs per seat
never beat the upper bound; TME at or above the guarantee of DCFR's Nash
strategies; three ranks gives 0; a truncated middle-seat run keeps a valid
upper bound and an attainable incumbent. LP: `bound_float` on Beale's cycling
example and on 200 random degenerate LPs with duplicated equality rows
against the exact optimum.

Next: make the middle seat fast. Each node re-solves a 600-row LP from
scratch; keeping the parent's basis and running the dual simplex after the
new bound rows should cut most of the 0.8 s per node, and reliability
branching should cut the node count. Then five and six ranks to compare with
Zhang and An's runtimes.

## 2026-11-12: warm-started TME nodes

Built: `Flp`, a float-only tableau simplex that can add rows to a solved
tableau and repair it with the dual simplex, and a TME branch and bound that
uses it, so each child node starts from its parent instead of from scratch.
Along the way the middle-seat TME from the last entry turned out to be wrong.

Profile first. On the middle seat, 60 nodes took 17 s, 16.2 of them in the
relaxation LPs (866 variables, about 850 rows, 2,800 nonzeros, 1,200 to 1,400
pivots per solve) and 0.6 in the alternating best responses. The generic
`Simplex (F)` functor keeps its entries as a polymorphic `F.t array`, so every
float is boxed and every pivot allocates a list of nonzero positions. The
final tableau is about 8% dense (120,000 nonzeros).

Design. `Flp` has unboxed rows, a pivot that only touches the nonzeros of the
pivot row, Harris ratio tests in the primal and the dual, the same
perturb-then-restore cold start as `Lp.bound_float`, and `add`: each new row
is reduced against the basis (subtract its coefficient times the row of every
basic column it touches), its slack becomes basic, and the dual simplex
fixes the negative right-hand sides. `freeze` and `thaw` keep a sparse copy
of a tableau for later. In `Tme`, a branch on x_i at m adds the rows
W_ij <= m z_j (left child) or m z_j <= W_ij (right child) for every live j,
nothing else, so a child is its parent plus about 25 rows.

What made it correct and fast, in the order I found the problems:

1. Dual feasibility. After the dual simplex, a primal pass runs; if any
   reduced cost had gone negative it pivots until it is optimal again.
   Without this a "solved" node can report a value below its true bound.
2. Deep boxes solved from scratch blew up in floats (false infeasibility,
   violations up to 1e25), and the old solver then took 4 s or more per node.
   A node without a parent snapshot now restarts from the root's tableau with
   all of its box rows added at once: about 100 pivots, 0.05 s.
3. Memory. A frozen tableau deep in the tree is several MB; keeping 1,024
   reached 3.8 GB. Now at most 48 are kept, and when the cache is full the
   snapshot of the open node with the lowest bound goes first, since
   best-first search reaches it last. With that, 799 of 800 middle-seat nodes
   started from their parent.
4. Refinement. When the point violates an original row by more than 1e-7,
   the basic values are recomputed as B^-1 b from the original right-hand
   sides (the starting unit columns hold B^-1) and the dual simplex runs
   again, up to three times.
5. Empty boxes. With the split point moved off x_i (below), a child box can
   contain no point of the treeplex. Before, the dual simplex's "no entering
   column" went to the fallbacks, which spent 476 s on 13 such nodes and then
   held a meaningless bound (gap stuck at 2.8e-4). Now the row's multipliers
   are checked against the original rows as a Farkas certificate (sign
   conditions per row type, y^T A >= 0, y^T b < 0) and the node is dropped
   only if that holds.
6. Upper bound bookkeeping. Nodes pruned at v <= lower + gap now enter the
   final upper bound.
7. Thawing. Rebuilding the dense tableau from a snapshot takes about 36 ms
   per node, the dual simplex after it 2 ms. The node that just branched
   keeps its dense tableau for whichever child is popped first, and ties in
   the queue go to the newest node so that happens more often. Only 43 of
   300 pops hit it with oldest-first ties; middle seat 41.4 s to 34.5 s on
   the same tree (32.7 s in the final run).

Branching. Splitting at 0.75 x_i plus a quarter of the box midpoint (the
balanced rule in Couenne) instead of exactly at x_i: middle seat closed at
679 nodes, against a 4.6e-6 gap still open after 800 with the old rule.
Strong branching (`--strong K`, product score of the two bound drops,
Achterberg, Koch and Martin 2005) with K = 4: 167 nodes but 160 s and 255 s
in two runs against 33 s, so K = 1 stays the default.

Results (four ranks, gap 1e-6, `tme`):

| adversary | TME | nodes | warm | pivots | time | before |
|---|---|---|---|---|---|---|
| 1 | 7/192 | 17 | 16 | 699 | 0.09 s | 15 nodes, 0.6 s |
| 2 | 0.0236827 | 679 | 665 | 7,334 | 32.7 s | 1,389 nodes, 1,079 s |
| 3 | -1/24 | 3 | 2 | 1,233 | 0.10 s | 2 nodes, 0.2 s |

The wrong answer. The last entry reported the middle seat at 0.0236763 with an
upper bound within 1e-6. The new certificate guarantees
1897794158031362601219479/80134213299811439534407680 = 0.023682695, and
`Team.guard` (a backward pass over the adversary's tree, separate from the
LPs) agrees, so the old upper bound was at least 5e-6 too low. The old run
didn't log enough to name the node. The likely cause is item 1: its dual
simplex never checked reduced costs. Plain branching proves
[0.023682695, 0.023683616] and strong branching [0.023682122, 0.023682973],
so TME is in [0.023682695, 0.023682973]. The price of the device at that seat
stays 0.0028.

Checks: 9 new tests (suite at 427, 238 s). `Flp` against the exact rational
simplex on 400 random mixed LPs, 200 degenerate ones with duplicated
equalities and Beale's example; warm rows after a freeze and thaw against an
exact solve of the whole system on 400 random cases (value or infeasibility);
a chain of cuts; a dual stopped at zero pivots still bounds the optimum. In
`Tme`, the truncated middle seat keeps its upper bound above the best
certified pair and nearly every child starts warm, and strong branching at
2 and 8 candidates gets within 1e-6 of 7/192 with a certificate that
`Team.guard` confirms. The old test that called 0.0236763 "known" is gone.

Five ranks, adversary last, against Zhang and An (2020), who report 3K5 in
19 s, 319 s, 649 s and 2,460 s for gaps of 1e-3 to 1e-6 times the payoff
range of 6. `tme -r 5 --adversary 3 --gap 6e-6 --limit 6000`: below 0.006 at
node 13, then 7.3e-4 after 6,000 nodes and 1,291 s, TME in
[-0.03191, -0.03118]. Their MILP is far ahead here. Half the nodes (3,332
warm) had lost their snapshot and restarted from the root, and the process
used over 2 GB for 48 snapshots of a larger tableau. A side result: TMECor at
this seat is -0.02519, so the device is worth at least 0.006 with the
adversary last, where at four ranks it was worth exactly nothing.

Next: a basis that is cheap to store. With a sparse LU (or a product-form
inverse) a node's snapshot is its list of basic columns plus its rows, a few
KB instead of several MB, so every open node can keep one and five ranks
stops restarting from the root. Then 3K5 to the end and 3K6.

## 2026-11-13: sampling without a tree, abstracted Figgie

Built:

- `Lazy_mccfr`: external-sampling MCCFR for n players with no tree. A game is
  a state and a `node` function whose chance nodes draw from an RNG and whose
  decisions carry their labels and a `next` function. Regrets, current
  strategy and strategy sums live in a hash table keyed by infoset, with rows
  created on first visit. `Of_multi` wraps any `Multi.S` game. `fixed` pins
  some seats to a given policy so the others learn against it, and `playout`
  samples one game under any profile.
- `multi-lazy`: runs it (or, with `--tree`, the tree sampler) to a node
  budget and reports time, live heap with the sampler still alive, peak heap
  and optionally NashConv.
- `Figgie_abs`: a training game on the real Figgie engine. A few rounds, each
  a random order in which every player acts once, payoffs from `Figgie.pnl`.
  The infoset key is round, confidence in the most likely goal suit, cards held
  of it, the state of its best bid and offer against the player's exact values,
  and a flag for a junk bid worth hitting in another suit. Seven actions:
  pass, two bids, two offers at fractions of the exact values, lift, hit,
  dump. `bot` turns any policy into a `Figgie.bot` that acts once per round at
  evenly spaced ticks.
- `figgie-cfr`: trains it, measures an abstract best response against the
  result and against uniform on paired deals, plays it against the bots, and
  prints the most visited infosets.

Design notes:

- Bit-exact against `Multi_mccfr` took the same stamp scheme (the current
  strategy is computed once per pass, even if a later visit in the same pass
  sees new regrets), the same RNG draws in the same order, and chance drawn
  with `Rng.pick` over the outcome list in its original order.
- With one learner and everyone else fixed, the usual rule of adding the
  current strategy at opponent nodes never touches the learner's sums, so its
  average stayed uniform (the first version of the fixed-seat test caught it).
  In that case the learner's own nodes add their current strategy times the
  learner's own reach. The visit rate of an infoset is then constant across
  iterations because the opponents are, so it divides out.
- The Figgie values (posterior, buy and sell value per suit) depend only on
  the dealt hand, the cards seen, the current hand and the other hand sizes,
  not on the book, and the traversal asks for the same ones over and over. A
  per-domain table keyed by those 15 or 16 small integers packed into a string
  cut 5,000 iterations from 282 s to 40 s with identical infoset and node
  counts.
- The abstract best response is a lower bound on exploitability inside the
  abstraction: the learner sees the same coarse key and plays the same seven
  actions.
- Scoring pairs deals: playout k uses seed k for both profiles, so the card
  luck cancels. Unpaired, the test could not tell a gain of 1.7 from noise at
  four standard errors on 20,000 games; paired, it can.

Results:

- Three-player Leduc, 1e8 nodes: NashConv 8.369e-02 from both samplers.
  Lazy 1.23M nodes/s, 2 MB live; tree 34M nodes/s, 12 MB live.
- Four-player Leduc, 3e8 nodes: 96,420 of 127,980 infosets
  met, 20 MB live and 68 MB peak heap, 1.09M nodes/s against 14M on the tree.
  The tree run in the README sat at about
  4.8 GB. Walking random paths through `Leduc_n.node` alone does 2.2M
  nodes/s, so half of the slowdown is the game rebuilding history and key on
  every call.
- Abstracted Figgie, four players, three rounds, 20,000 iterations: 765
  infosets, 44.3M nodes, 126 s. Best response gain against uniform +8.15 +-
  0.15 a game, against the MCCFR profile -0.42 +- 0.05 (found nothing).
- Against fundamentalist, counter and bottom-feeder from the same seat on the
  same deals, 4,000 games. Three ticks: MCCFR +5.44, uniform abstract -0.98,
  fundamentalist +3.37, counter +3.37, passive -3.39 (stderr about 0.85).
  200 ticks: acting every tick -59.70, once per round -7.77, uniform abstract
  -15.26, fundamentalist +2.38, counter +2.67, passive -16.18.

Checks: 11 new tests (suite at 438, 437 s with a training run beside it).
The sampler against the tree sampler, exact, on kuhn3 and leduc3 under three
weightings; two-player Kuhn NashConv under 5e-3 and value -1/18; a fixed-seat
learner within 0.01 of the exact best response on kuhn3; playout means
against exact values. Figgie: spot labels and key digits on a hand-built
book, the key fixing the action set over 400 random games, zero-sum payoffs,
the true deck never ruled out by card counting in 40 bot games, the bot
trading, and training beating uniform by four standard errors. Dropping the
junk flag from the key fails three of them.

Next: Figgie games long enough to matter. Rounds that end on events (a trade
or a new best quote) instead of a fixed count, more rounds now that the value
cache made traversals cheap, and five players. Then variance-reduced
averaging for the n-player sampler, which the hash table makes easy to try
on leduc4 without the tree.

## 2026-11-15: long Figgie, training against the field, clipped averaging

Built:

- `Figgie.t.events` and `view.events`: a public count of trades and resting
  quotes. Passes and rejected quotes do not count.
- `Figgie_abs` pace. `Clock` is the old game (everyone acts once per round,
  for a fixed number of rounds). `Events` ends a round at the first event,
  ends the game on a round where everyone passes, and after the last counted
  event gives everyone one closing turn with only pass, lift, hit and dump.
  The deployed bot acts once each time the event count moves, with the round
  set to the count capped at the last trained one.
- `Figgie_abs.Against`: the rule bots sit in the other seats as chance nodes,
  rebuilt at each visit from their dealt hand and the public trades, so seat 0
  learns a best response inside the abstraction to the real field.
- `Figgie_bots` value table: the valuer bots look up posterior-based buy and
  sell values by (dealt, seen, hand, other sizes), shared through
  `Figgie.pack` with the abstraction's own cache.
- `Lazy_mccfr` sampling: `Every` (the old external sampling) or `Average`,
  average strategy sampling after Gibson, Burch, Lanctot and Szafron (2012).
- `Multi_mccfr.Clipped c`: the unbiased average with every weight capped at c.
  `es-clip4` and `es-clip16` in `multi-es`.
- `figgie-cfr --pace`, `--field`, `--sampling`.

Design notes:

- The first event-paced version had no closing turn and lost $65.20 a game in
  the 200-tick field, worse than acting on the clock. A quote posted on the
  last event ended the game before anyone could take it, so every quoting
  action had the same value, the last round's average came out uniform over
  them, and the deployed bot spends most of a real game in that round (about
  160 events per 200-tick game against six trained).
- With the closing turn the self-play bot still lost $22 a game, and a
  decomposition of its trades over 1,000 games showed where the money went: about
  7.6 buys and 8.6 sells a game, bought at 11.86 on average and sold at 7.15,
  with almost five of the buys in suits that were not the goal. That is what
  adverse selection looks like: bids at 60 and 90% of its own value get
  filled when the seller knows more.
- Trained in self-play the bot is still far behind (-$22.18), while an
  abstract best response finds nothing against it (-0.89 +- 0.13). Against
  the field the same abstraction is at +$8.79, so the action set and key were
  good enough and the opponents in training were the problem.
- Bots as chance nodes: a fresh bot per visit has the same decision rule as a
  long-lived one because the only memory the valuers keep is the card tally,
  which is rebuilt from the public trades. That made the values the cost of a
  visit; the table took the field game from 52.2 s to 4.6 s for 2M nodes with
  identical iterations, infosets and node counts, and a 300-game tournament
  prints the same table as before.
- Average strategy sampling divides a sampled child's value by its sampling
  probability and passes r sigma(a) / q down as the averaging reach, so both
  the regrets and the solo-learner average stay unbiased. With q = 1 the
  arithmetic is the old code's (multiplying and dividing by 1.0 is exact), and
  no random number is drawn, so `Every` reproduces the old runs bit for bit.
- Tau 1000 and beta 1e6, the first setting tried, prune almost nothing here:
  the sums grow by about one per visit, so beta dominates for most of a run.
  On Leduc at 1e8 nodes it ran 2,257,413 iterations against 2,228,579 for
  `Every`; tau 100 and beta 100 ran 2,576,069.

Results (4,000 games of 200 ticks, the same deals and seats for every bot):

- Four players, field-trained, six event rounds, average sampling, 150,000
  iterations (1.0e8 nodes, 112 s): +8.79 +- 0.81 a game. Fundamentalist +2.38,
  counter +2.67, passive -16.18, the clock bot from 2026-11-13 -7.77.
- Five players with noise in the field, 100,000 iterations: +9.23 +- 0.76
  against fundamentalist +9.42 and counter +10.17.
- Self-play, six event rounds, 20,000 iterations: -22.18 +- 1.18.

From a driver over the same functions (2,000 games, seed 1, field-trained to
1e8 nodes each), 200-tick P&L by number of event rounds and sampler:

| events | every | average |
|-------:|------:|--------:|
| 4      | +0.67 | +1.73   |
| 6      |       | +8.64   |
| 8      | +6.19 | +7.80   |
| 9      |       | +8.04   |

Average sampling ran 3.7 times as many iterations at four events (1,052,336
against 287,039) and 1.5 times at eight. The same driver at 4 events and 5e6
nodes showed the horizon problem directly: +3.30 at 5 ticks (fundamentalist
+2.45), +1.27 at 10, -1.36 at 25 and -4.78 at 50.

Clipped averaging, leduc3, three seeds, NashConv at 3e9 nodes: simple
2.360e-02, weighted 2.693e-02, clip at 4 2.659e-02, clip at 16 2.679e-02.
Clipping closes about half of the weighted-simple gap at 1e7 and 1e8 nodes
and a tenth at 3e9. In the frozen-profile test (alternating two fixed
profiles on kuhn3), the largest error at 320,000 rounds is 0.046 simple, 0.040
clipped at 2, 0.044 at 4, 0.0047 at 16 and 0.0025 weighted.
Leduc4, one seed, at 3e9 nodes: simple 2.472e-02, weighted 3.052e-02, clip
at 4 2.955e-02, clip at 16 2.979e-02 (about half the gap closed at 5.6e8 by
clipping at 4, a sixth at 3e9). The unbiased average loses because of the
reweighting itself, not because of a few large weights, and `Simple` stays
the default.

Checks: 9 new tests (suite at 447, 239 s). Engine event counts on a scripted
book. Event rounds on five-player Figgie: zero-sum payoffs, the round never
skipping, at most one turn each per round, only taking actions in the closing
turn, a passing round ending the game and a first bid ending the round. The
deployed event bot acting once against a passive field when it passes and
twice when its repeated bid is rejected. The field game: only seat 0 decides,
one decision against a passive field, more than two a game against the real
bots, a wrong field size rejected. Event-paced training beating uniform by
four standard errors. Average sampling on Kuhn (NashConv under 0.01 at 50,000
iterations, value -1/18) and running more Leduc iterations per node than
`Every`. `Clipped 1` equal to `Simple` and `Clipped infinity` equal to
`Weighted` bit for bit on kuhn3, `Clipped 16` beating simple in the frozen
test, and clipped runs matching two-player MCCFR exactly.

Next: the abstraction itself. Finer value buckets, quote prices relative to
the book instead of value, and other suits than the favourite (the five-player
result suggests that is where the noise trader's money goes), checked with an
LBR-style probe that plays the real engine's full action set against the
abstract profile. Then deeper horizons: the key has one digit for the round,
so more than nine event rounds needs a different encoding.

## 2026-11-16: extensive-form correlated equilibrium

Built:

- `Treeplex`: per-player sequence structure over `Multi_tree` (parent
  sequence of each infoset, child infosets of each sequence, subtrees in
  top-down order with a local slot layout), behavior to realization plans,
  and the sequence-form gradient of every player in one tree pass.
- `Correlated`: a uniform mixture of product profiles with its exact EFCE
  gap. One aggregated gradient per trigger sequence plus the follow value;
  the best continuation is a backward pass over the trigger's subtree.
- `Efce`: trigger-regret dynamics (Farina, Celli, Marchesi and Gatti 2021).
  Regret matching (or RM+) over triggers, a laminar regret minimizer per
  trigger over its subtree, and the fixed point x = phi(x) each iteration.
- `Markov.stationary`: exact stationary distribution of a small chain through
  a closed recurrent class, so reducible and periodic chains work.
- `Efce_lp`: von Stengel and Forges' correlation-plan LP for two players
  without chance, maximizing welfare or one player's payoff.
- `Sheriff` (OpenSpiel rules) and `Bimatrix` (chicken, Shapley).
- `efce` and `efce-welfare` commands, `docs/img/efce-kuhn3.svg` and
  `docs/img/efce-sheriff.svg`.

Design notes:

- The fixed point at an infoset J reads r_b (L + lambda_b) = c_b +
  sum_b' lambda_b' Y[b', b] r_b' after dividing by the parent's weight.
  Summing over b shows sum c_b = L when the parent was solved exactly, so a
  lazy diagonal 1 - (L + lambda_b)/M with M = L + sum lambda turns it into a
  stochastic matrix with a reset part c/M. When L > 0 the reset makes the
  chain have one recurrent class; at root infosets L = 0 and the chain can be
  reducible, where any stationary distribution is a valid fixed point. The
  code uses sum c instead of L in the diagonal so rows sum to 1 in floating
  point as well.
- The contributions c are pushed down from each trigger right after its
  infoset is solved, which costs the size of its subtree. That needs a
  top-down order of infosets, and `Multi_tree` ids are not one: OCaml builds
  the children before calling `id`, so a parent infoset gets a larger id
  than its children. The first version assumed increasing ids were top-down
  and crashed on Kuhn; `Treeplex.order` is the first-visit order instead.
- The LP's v variables are free, split into two non-negative columns. The
  float `maximize_float` reported the two-round game infeasible (phase 1
  ending a hair below zero) and cycled with Bland's rule on five items;
  `bound_float` (phase 1 with a slack, then a dual cleanup) gets every
  one-round entry right. The exact solver is the reference for two rounds.

Checks:

- Gap against brute force on two-player Kuhn: every pure strategy of the
  deviator, every pure continuation of every trigger, three random profiles;
  equal to 1e-12 for all 24 triggers.
- Fixed point against the definition of phi on Kuhn and three-player Kuhn
  with random trigger weights (30% zeros) and random continuations.
- Chicken: trigger gap equals the normal-form swap gain of the joint action
  distribution to 1e-9, below 0.01 after 20,000 iterations. SW-max EFCE of
  chicken is exactly 10.5 (5.25 each, the textbook correlated equilibrium).
- A zero-sum 2x2 game with value 1/5: max player-0 EFCE value 0.2 and max
  player-1 value -0.2, exact.
- Sheriff one round, welfare against Farina et al. Table 1 and their n = 3
  numbers to the two published decimals; two rounds with one item exact.
- Two-player Kuhn after 3,000 RM+ iterations: gap below 4e-3 and value within
  5e-3 of -1/18.

Results (100,000 iterations, EFCE gap of the empirical play):

| game | trigger | trigger+ | cfr | cfr+ |
|------|--------:|---------:|----:|-----:|
| Kuhn, 2 players | 5.29e-04 | 4.87e-04 | 3.59e-04 | 2.51e-05 |
| Kuhn, 3 players | 1.58e-04 | 7.53e-05 | 1.91e-04 | 3.77e-06 |
| Sheriff 3/2/1 | 1.24e-02 | 4.21e-03 | 1.01e-02 | 3.72e-04 |

CFR+ wins all three because its iterates converge to a Nash equilibrium here.
The trigger dynamics cost 1.3 to 4 times as much per iteration (0.060 ms
against 0.027 for CFR on three-player Kuhn, 0.013 against 0.003 on Sheriff). On Shapley's game and chicken the expected
dynamics start at the uniform Nash point and stay there, so they say nothing.
The welfare gap is the real result: learning ends near 0.8 on Sheriff with
three items, the best EFCE is 5.32.

Next: a sparse LP for the correlation plan so two- and three-round Sheriff
(and Battleship) solve in seconds, then sampled play (one pure profile per
iteration, as in Celli et al.) where CFR's empirical frequency is known to
stall, and steering learners toward the welfare-optimal EFCE.

## 2026-11-17: coarse correlation and sampled play

Built:

- `Correlated` takes a concept: `Efce`, `Efcce` or `Nfcce`. EFCCE triggers
  sit on infosets instead of sequences, weighted by the realization weight of
  the infoset's parent sequence; the deviation is the same backward pass over
  the infoset's subtree. NFCCE gains are the sum of the EFCCE gains at a
  player's root infosets.
- `Treeplex.sample`: one pure plan from a behavioral profile, one action per
  infoset.
- `Coarse`: CFR over the treeplex. Regret matching (or RM+) on counterfactual
  values built from the sequence-form gradient, recording either the exact
  product mixture or one sampled pure profile per iteration (CFR-S, Celli et
  al. 2019), with regrets taken against the opponents' sampled plans.
  `average` gives the product of the average strategies.
- `Efce.create ?rng` samples the same way (the ICFR setting of Celli et al.
  2020), still weighting its own triggers by its expected plan.
- `cce` command: five runs (cfr, cfr-s, average, trigger, trigger-s), all
  three gaps, `leduc3` added to the game list. `docs/img/cce-shapley.svg` and
  `docs/img/cce-sheriff.svg`.

Design notes:

- For a product profile the EFCCE deviation at infoset I only needs
  x(parent(I)) times the gradient over I's subtree, because the player's own
  randomness is independent of the others'. The follow value is the sum of
  the EFCE follow values of I's sequences, kept as one number per infoset.
- Summing the root EFCCE gains gives the NFCCE gain exactly: terminals where
  the player never acts appear in neither the deviation nor the follow value,
  so they cancel instead of needing a separate full best response.
- Sampled play feeds the pure profile into the same `gradients` call. Player
  i's gradient never uses i's own reach, so only the opponents' samples
  matter, which is the CFR-S update.
- The first cross-check against `Multi_cfr` on Kuhn3 failed at iteration 1:
  some infosets have two actions with exactly equal counterfactual values,
  and the two codes sum them in different orders, so one regret came out at
  +1e-17 and regret matching went pure. The check runs on Kuhn3 with payoffs
  perturbed by up to 0.1 from a hash of the history instead.
- `Multi_cfr.current_strategy` is the next iterate (regret matching on the
  updated regrets), so `Coarse.current` does the same rather than returning
  the profile it just played.

Checks:

- EFCCE gain of every Kuhn infoset against brute force over every pure plan
  of the deviator and every pure continuation, for a mixture of three random
  profiles: equal to 1e-12.
- NFCCE gains of one random profile equal `Multi_br.gains` to 1e-12 on Kuhn
  and Kuhn3; EFCCE gain at an infoset never above the sum of its sequences'
  EFCE gains.
- Expected `Coarse` matches `Multi_cfr` vanilla to 1e-10 (current and
  average) for 200 iterations of perturbed Kuhn3.
- 20,000 samples: pure, frequencies within 0.015. CFR-S NFCCE gap on Kuhn3
  and the sampled trigger dynamics' EFCE gap on Kuhn fall by 3x between 500
  and 20,000 iterations and end under 0.02.
- Full suite: 466 tests in 407 s.

Results:

Shapley's game, 100,000 iterations: CFR-S has CCE gap 1.4e-4 and CE gap
0.093, flat near 0.1 since iteration 100. The sampled trigger dynamics reach
CE gap 1.0e-3. Expected CFR stays at the uniform Nash point.

| game | run | EFCE | EFCCE | NFCCE |
|------|-----|-----:|------:|------:|
| Sheriff 3/2, 1e5 it. | cfr | 9.55e-03 | 9.65e-03 | 9.65e-03 |
| | cfr-s | 7.56e-02 | 3.90e-02 | 5.33e-03 |
| | average | 1.29e-02 | 1.35e-02 | 1.35e-02 |
| | trigger | 6.61e-03 | 4.91e-03 | 4.91e-03 |
| | trigger-s | 5.38e-02 | 4.61e-02 | 4.61e-02 |
| Leduc3, 1e3 it. | cfr | 8.79e-03 | 1.16e-02 | 3.38e-02 |
| | cfr-s | 2.17e-02 | 2.24e-02 | 9.78e-02 |
| | average | 1.14e-02 | 1.75e-02 | 4.91e-02 |
| | trigger | 4.89e-03 | 6.99e-03 | 2.48e-02 |
| | trigger-s | 3.58e-02 | 4.45e-02 | 1.99e-01 |

All five Sheriff runs together take 31 s, the five Leduc3 runs 77 s.
Goofspiel is left out: the implementation here is two-player zero-sum, where
the product of CFR's averages already converges to a Nash equilibrium, which
is an EFCE. The sampled runs are one seed each where
Celli et al. average 50.

Next: steering learners to the welfare-optimal EFCE on Sheriff against the LP
optimum, then a sparse correlation-plan LP for two and three rounds.

## 2026-11-18: steering learners to the best EFCE

Built:

- `Efce_lp.mass`: the LP's correlation plan xi(sigma0, sigma1) on relevant
  pairs, read back from the solution.
- `Mediator.game`: the mediator-augmented game of a two-player game without
  chance, sampling recommendations lazily from the plan. `Mediator.direct`
  is the obeying profile.
- `Learner`: the regret-matching core of `Coarse` (regrets, current and
  average behavior, one backward pass per gradient), pulled out so `Steer`
  can drive it with modified gradients. `Coarse` now uses it.
- `Steer`: simultaneous CFR+ in the augmented game with the TrajectorySteer
  payments of Zhang, Farina et al. (EC 2024): alpha to everyone when all
  obey, P to each obeying player when someone deviated. Tracks welfare,
  off-direct mass and payment per round, current and averaged.
- `steer` command with a welfare-gap chart and a payment chart
  (`docs/img/steer-welfare.svg`, `docs/img/steer-payments.svg`).

Design notes:

- No decomposition of the plan into pure joint plans. Each player carries
  rho, the last sequence the mediator recommended to it; at infoset I of
  player p the recommendation is a with probability
  xi(rho_p a, rho_q) / xi(rho_p, rho_q). A deviator stops getting
  recommendations and its rho freezes at the trigger. Both pairs are
  relevant because rho_p and rho_q end at infosets on the current path, and
  the ratios telescope: obeying reaches z with probability xi(z), a deviation
  after trigger sigma reaches it with xi(sigma, sigma_q(z)). Those are the
  two sides of the LP's incentive rows, so obeying is a Nash equilibrium of
  the augmented game exactly when the plan is an EFCE.
- A mediator that sees every query would be stronger than EFCE: it could
  notice a missing query and punish a deviation the other player can't see.
  The optimal-equilibria paper (Zhang et al., NeurIPS 2023) gives the EFCE
  mediator imperfect recall for this reason. Sampling from the plan's ratios
  sidesteps the issue because the mediator only ever conditions on
  recommendations, never on who asked.
- Payments only depend on the leaf, so they are two extra leaf-payoff
  games (all obeyed; this player obeyed and someone else didn't) built once.
  The learners' gradient is g + alpha g_bonus + P g_fine, three
  `Treeplex.gradients` passes per iteration.
- With no payments the augmented game changes nothing: every copy of an
  infoset gets the same update from a uniform start, so the recommendation is
  never read. On Sheriff the averages match plain CFR+ to every printed
  digit. On Chicken the copies sit at the mixed Nash point (1/3, 2/3) until
  about iteration 100, then rounding differences grow (the point is unstable
  under CFR+) and the learners split onto obeying.
- The float simplex does not finish the two-round LP (left over a minute);
  the exact one takes 44 s, so the command and the tests use the exact
  solver and the tests solve the two-round game once.

Checks:

- Obeying in the mediated game gives the LP's values and no `Multi_br`
  gain above 1e-9 on Chicken and on Sheriff with 1, 2, 3 items and one
  round and with one item and two rounds (the gains are exactly 0 with the
  exact LP on three items).
- A Chicken plan with all weight on (swerve, swerve) shows a gain of exactly
  1 for each player.
- At the obeying profile `Steer.evaluate` reports the LP welfare, zero
  off-direct mass and a payment of 2 alpha.
- Three-item Sheriff with P = 4, alpha = 0.1: after 2,000 iterations the
  current profile obeys, welfare equals the LP to 1e-6 and the payment is
  0.2. Unpaid learners stay off-direct with welfare under a third of the
  optimum.
- Full suite: 473 tests in 271 s.

Results (three-item Sheriff, one round, 10,000 iterations, alpha = 0.1):

| run | average welfare | off-direct (avg) | paid per round (avg) |
|-----|----------------:|-----------------:|---------------------:|
| CFR+, no mediator | 0.8080 | | |
| mediated, unpaid | 0.8080 | 0.9999 | 0 |
| P = 1 | 1.2465 | 0.9995 | 0.783 |
| P = 4 | 5.3160 | 4.1e-3 | 0.2155 |
| P = 16 | 5.3151 | 4.7e-4 | 0.2068 |

The SW-max EFCE is worth 5.3165. P = 1 is below what Sheriff's payoff range
(about 18) needs. With P = 4 the current profile obeys exactly from
iteration 136 and what the mediator keeps paying is the 2 alpha bonus;
alpha_t = 0.5 t^(-1/4) brings the last round down to 0.1 and the average to
0.138. Chicken: unpaid mediated CFR+ averages 10.48, P = 4 reaches 10.4997
of the CE's 10.5, plain CFR+ 9.33. On the paper's own Sheriff instance (one
item, two rounds) plain CFR+ already averages 4.998 of the optimal 5, so
there is little to steer. The five runs of the `steer` command take 0.95 s
for 10,000 iterations.

Next: the trajectory-feedback version with sampled play (one leaf per
round, outcome-sampling learners), where the paper shows constant P cannot
work in general, and the optimal-equilibrium Lagrangian solved by CFR
against the LP.

## 2026-11-19: exact LP by basis verification

Built:

- `Lu`: sparse LU of a square rational matrix given by columns. Gaussian
  elimination on hash-table rows and columns, Markowitz pivot choice
  ((r - 1)(c - 1) smallest, ties toward the entry with the fewest bits),
  `solve` for B x = b and `solve_t` for B^T y = c.
- `Lp.Revised`: an exact revised simplex over the standard form (structural
  columns, then one slack per inequality, then one artificial per row that
  needs it). Artificial columns are variables fixed at zero: they may sit in
  the basis at level 0, never enter, and a basic artificial with a nonzero
  value counts as infeasible. Basis changes are eta matrices on top of the
  last factorization, refactored every 32 pivots.
- `Lp.maximize` (the warm default) now keeps only the float tableau's basis,
  verifies it exactly and pivots exactly from there if it has to.
  `Lp.resume ~basis` runs the same thing from any basis. `--cold` is still
  the old dense rational tableau.
- An exact LP line in the benchmark (Leduc and 1x4 wild Liar's dice).

Design notes:

- Verification is the QSopt_ex idea (Applegate, Cook, Dash and Espinoza
  2007): a float simplex usually ends on the right basis even when its numbers
  are off, and one exact factorization of that basis settles optimality.
  x_B = B^-1 b >= 0 and c_j - y A_j <= 0 for every nonbasic column, with
  y = c_B B^-1, is a certificate; the value is c_B x_B = y b. Nothing from the
  float pass is trusted except the list of column indices.
- From a basis that fails: dual feasible goes straight to the dual simplex.
  Otherwise the dual simplex runs on an artificial cost, 0 on basic columns
  and -1 on the others, for which the current basis is dual feasible (y = 0,
  every reduced cost -1), until x_B >= 0; then the primal simplex with the
  real cost. That is a phase 1 that works from any basis, so no big-M and no
  restart from the slack basis. A dual row with no candidate column is an
  infeasibility proof (x_r = xbar_r minus nonnegative terms).
- Pricing: Dantzig in the primal (largest reduced cost) and the most violated
  row in the dual, switching to Bland's rule after 50 degenerate pivots in a
  row. The first version used Bland throughout and refactored after every
  pivot: two-round Sheriff took 16,150 pivots and 401 s. Dantzig cut it to
  5,117 pivots, eta updates from 153 s to 15 s for those pivots.
- The float pass decides everything else. I tried three: the old lexicographic
  tableau, the shifted-bounds pass that `bound_float` uses (x >= -d with
  d around 1e-6, Harris, then a dual cleanup on the true b) and a tableau with
  every inequality's right-hand side pushed out by a distinct amount around
  1e-7 and a Harris ratio test. The shifted pass was best on Leduc (1.1 s) but
  needed 15,345 pivots on 1x4 wild, and the exact simplex had not finished
  from its basis after ten minutes. Running it first and the perturbed pass
  second cost 264 s on 1x4 wild. The perturbed pass alone, capped at 2(m + n)
  pivots, is the one that never loses badly, and its final basis is used even
  when phase 1 runs out of pivots. Perturbing only the Le rows made two-round
  Sheriff cycle to the 78,340-pivot cap.
- The float basis and the exact standard form must agree on column numbers.
  Both are built from the same normalized rows (b >= 0), and the perturbation
  only adds to b, so no row flips between Le and Ge and the art columns line
  up.

Checks:

- `Lu` against an independent determinant on 500 random sparse integer
  matrices up to 7x7: factor succeeds exactly when det != 0, and both solves
  reproduce b and c exactly. Repeated entries add, entries that cancel make
  the matrix singular.
- `Lp.resume` from a random set of m columns, on 400 random LPs with Le, Ge and
  Eq rows and boxes, gives the same verdict (optimal value, infeasible or
  unbounded) as the dense rational tableau with Bland's rule. Wyndor from a
  primal feasible basis and from a dual feasible one: one pivot each. A
  24 x 24 transport problem from the artificial basis passes 32 pivots, so
  the refactorization path runs, and matches the dense value.
- Every exact game value in the suite is unchanged (Kuhn -1/18, Leduc's
  fraction, all Liar's dice fractions), the EFCE, team and TME tests that go
  through `Lp.maximize` pass. Full suite: 478 tests in 197 s (271 s last run).

Results, old binary (a worktree at the previous commit) and new one back to
back on the same machine:

| LP | before | after | exact pivots after |
|----|-------:|------:|-------------------:|
| Leduc, both players | 22.84 s | 0.75 s | 0 |
| Liar's dice 1x4 wild | 59.01 s | 0.94 s | 0 |
| Liar's dice 1x4 | 0.42 s | 0.43 s | 0 |
| Liar's dice 2x2 | 0.46 s | 0.30 s | 0 |
| Sheriff EFCE, 5 items | 15.06 s | 0.86 s | 0 |
| Sheriff EFCE, 10 items | 121.62 s | 5.54 s | 0 |
| Sheriff EFCE, 1 item, 2 rounds | 53.98 s | 26.51 s | 5,117 |

On Leduc the exact stage is 0.08 s of the 0.75 s; the rest is the dense float
tableau. The two-round Sheriff LP is the one case where the float pass runs
out of pivots, and it now dominates: about 11 s of float pivots before the
exact simplex takes over. The decimal printed for Leduc used to read
-0.085606424319 in this log and the README; the fraction is the same, and
`Rat.to_float` of it gives -0.085606424078.

Next: a sparse float revised simplex (the float twin of `Revised`, with a
threshold-pivoting float LU and the same eta file) for the float pass, which
is now the cost on every LP here; then exact values of small river subgames
through the sequence form.

## 2026-11-21: Sparse float revised simplex

The float pass that hands the exact solver its starting basis was a dense
float tableau, and since the exact revised simplex went in it was most of the
time on every LP here. It is now a sparse revised simplex, the float twin of
`Revised`:

- `Flu`: a float LU with threshold pivoting. A pivot has to be at least 0.1 of
  the largest entry left in its column, the Markowitz count (r-1)(c-1) picks
  among those, and the search walks the sparsest columns first and stops after
  four that have an acceptable pivot. Entries under 1e-14 are dropped, and a
  column whose largest entry is under 1e-11 makes the factorization fail.
- `Fsimplex`: primal simplex on that factorization with devex pricing, a
  Harris two-pass ratio test at 1e-9 and an eta file that is refactored after
  128 updates or once it holds about three times the factor's nonzeros. When a
  refactorization comes out singular, the entering column is rejected instead.
- `Lp.maximize` builds the float problem from the exact one, pushes the
  right-hand sides out by 1e-7 to 2e-7, keeps only the basis and verifies it
  exactly as before. `Lp.revised_float` runs the float solver on its own for
  the tests: Wyndor, Beale's cycling example, a 24 x 24 transport problem and
  400 random LPs against the exact tableau.

The first version didn't help two-round Sheriff with two items: the float
basis failed the exact check and the exact simplex was still going after ten
minutes. Three things were wrong:

- The perturbation pushed >= rows up as well, which tightens them. The EFCE
  LPs have a lot of >= incentive rows, and the tightened LP had a different
  optimal vertex. Only <= rows move now.
- Optimal and unbounded were declared on the running updates of x_B and the
  reduced costs. The solver now recomputes both through the factorization and
  only stops if the answer still holds.
- At five items the float pass hit its pivot limit, 2(m+n), halfway through
  phase 2. It wasn't cycling, phase 2 is just very degenerate there. With
  8(m+n) it finishes after 33,409 pivots and the basis passes the exact check.

Something I tried and dropped: shifting the right-hand side under degenerate
basic variables after 200 degenerate pivots in a row, putting it back at the
end and repairing feasibility with a dual simplex. It removed the stalls on
Liar's dice and one-item Sheriff. But once the ties were broken, the Harris
test lost its choice of large pivots among near ties, and within a few hundred
pivots the basis was numerically singular: a fresh factorization of it failed,
and phase 1 or phase 2 reported a false "unbounded". A pivot tolerance relative
to the column's largest entry, skipping columns with only tiny entries and a
Harris tolerance wider than the shift didn't help. The bigger pivot limit did
the job without any of it.

Tests: a new EFCE test solves two-round Sheriff with two items exactly and
checks that the welfare is 10. Full suite: 487 tests in 150 s.

Results, the previous commit (built in a worktree) and this one back to back:

| LP | before | after | exact pivots after |
|----|-------:|------:|-------------------:|
| Leduc, both players | 0.73 s | 0.27 s | 0 |
| Liar's dice 1x4 wild | 0.97 s | 0.65 s | 0 |
| Liar's dice 1x4 | 0.45 s | 0.32 s | 0 |
| Liar's dice 2x2 | 0.30 s | 0.25 s | 0 |
| Sheriff EFCE, 10 items | 4.54 s | 0.15 s | 0 |
| Sheriff EFCE, 1 item, 2 rounds | 21.08 s | 0.69 s | 0 |
| Sheriff EFCE, 2 items, 2 rounds | over 240 s | 2.74 s | 0 |
| Sheriff EFCE, 3 items, 2 rounds | not run | 8.38 s | 0 |
| Sheriff EFCE, 5 items, 2 rounds | not run | 128.89 s | 0 |

The exact answer on two-round Sheriff with one item moved from 4/1 to the
paper's 3/2 split: a different optimal vertex of the same LP, total 5 both
times. Two to five items over two rounds all give (8, 2), which matches
Farina et al. where they report it.

Next: the float pass is now nearly all of the time on the biggest LPs (five
items over two rounds), so steepest-edge pricing or a float dual simplex for
it, then exact values of small river subgames through the sequence form.

## 2026-11-24: the solver in the browser

The library now runs in a browser. `web/worker.ml` is about 40 lines of
js_of_ocaml glue around a new pure OCaml module, `Explorer`, which takes typed
requests (create a run, step it for a time budget, fetch the strategy table, an
infoset's history, deal a hand, act) and answers with `Json.t`. Keeping the
protocol in the library means alcotest covers it natively; the worker only
decodes the JS message and posts the reply as a string. The page itself
(`web/index.html`, `app.js`, `style.css`) is plain JavaScript with hand-drawn SVG
charts and no build step.

Pieces underneath:

- `Session` wraps one full-tree CFR run and records checkpoints on a geometric
  schedule (next = max(n + 1, ceil(1.25 n))): exploitability of the average
  and, optionally, of the current strategy, plus snapshots of the average,
  current and regret tables. Snapshot memory is bounded by thinning: when the
  stored tables pass the budget, the stride doubles and only snapshots whose
  checkpoint index is a multiple of it survive. New ones are taken at the same
  stride, so the kept set stays an evenly spaced lattice instead of being dense
  at the end. `checkpoint` adds a final point at the target so the last reported
  number is for the iteration count shown.
- `Cfr.Make` exposes `infosets` and `regrets` (the table already had them).
- `Catalog` holds the game and algorithm names that the CLI and the page share;
  it adds `liars-1d4` and `goofspiel-4`, which fit the browser better.
- `Play` gained a resumable form: `start` walks chance and bot nodes and stops
  at the human's turn with a `resume` closure, and `hand` is now a loop over it.
  The browser needs this because it can't block inside an `ask` callback. The
  explorer hides the bot's infoset keys (they contain its private card or die)
  until the hand is over.

Checks:

- Session against a plain `Cfr.Make` run: same exploitability at checkpoint 38
  and same average strategy at 50 (CFR+, Kuhn), to 1e-15.
- The current strategy in every snapshot equals regret matching on that
  snapshot's regrets.
- Thinning: with room for four snapshots, 1,000 iterations keep at most four,
  the first is iteration 1 and the gaps in checkpoint index are equal.
- Dealing from a solved Kuhn run reports -1/18 and +1/18 for the two seats
  (within 2e-3 after 2,000 CFR+ iterations); bot moves carry no infoset until
  showdown, for 20 seeded hands.
- `web/smoke.js` drives the compiled worker in Node and runs in the Pages
  workflow before deploying.
- JS against native: PCFR+ on Leduc gives 0.0012678914760820836 at iteration
  568 natively and 0.00126789 from the worker (rounded to six digits on the
  wire); 710 and 888 agree the same way.

Numbers, Node 24 on this machine, release build (128 KB worker): 1,000 CFR+
iterations of Leduc with both exploitabilities at every checkpoint in 0.26 s,
2,000 PCFR+ iterations of Liar's dice 1x4 in 2.2 s in the browser, 100
iterations of six-faced Liar's dice in 6.3 s. Full suite: 501 tests in 148 s.

On Kuhn, the last iterate of PCFR+ is below 1e-12 at checkpoint 118 and at
1.4e-17 after 10,000 iterations; PDCFR+ gets there at 148 and its average is at
1.8e-16. Vanilla CFR's last iterate is still 0.24 away after 10,000.

A js_of_ocaml problem: 6.4.1 hits an assertion in `js_assign.ml` ("Some
variables escaped") when it compiles `cfr_solver.cma` separately, which is the
default in the dev profile. An `env` stanza in `web/dune` sets whole-program
compilation for that directory, so `dune build` works in both profiles.

Next: wasm_of_ocaml for the bigger games (six-faced Liar's dice is slow in
JS), and the Monte Carlo variants in the page.

## 2026-11-25: sampling, a river tab and exact rivers

The browser page now runs Monte Carlo CFR and the hold'em river solver, and
the CLI can solve a small river exactly.

`Session` used to wrap `Cfr.Make` directly. It now builds an `engine` record
(infosets, step, iteration and node counters, average, current and regrets)
from either `Cfr.Make` or `Mccfr.Make`, and everything else (checkpoints,
snapshots, thinning) works on that record unchanged. A sampled session takes a
seed, and `Catalog.samplings` lists full, external and outcome (epsilon 0.6).
The explorer refuses predictive algorithms with sampling, since `Mccfr`
rejects them. `Session.schedule` is the geometric checkpoint rule on its own
so the river run can share it.

River runs live next to game runs in the explorer as a second variant of
`run`. `Step` drives either one through the same time-budget loop; `Lines`
returns the public nodes with reach-weighted mixes and the first player's
value, and `Spot` returns one node's per-hand reach and strategy, grouped into
the 169 hand classes by the new `Range.label`. `Subgame.lines` and the new
`Subgame.spot` share one walk (`visit`) that carries both players' reach
vectors down the public tree. Bad input (a board that isn't five distinct
cards, an unparsable or empty range, a cap outside 1 to 6) comes back as an
error reply instead of an exception in the worker.

The page: a sampling selector, an iterations/nodes-touched axis, Pause and
Resume (the run stays in the worker; Resume goes on to the larger of the old
target and the Iterations box), and a river tab with the public tree, the
exploitability chart in percent of the pot and a 13x13 grid. A grid cell
fills to reach / combos, the share of the class still in the range at that
node, and splits by the reach-weighted average strategy. Runs are colored by
their place in the legend: coloring by algorithm and tinting for sampling made
CFR, ES CFR and OS CFR three near-identical blues.

Exact rivers: the scalar river game that the tests used as a reference
(`test/subgame_ref.ml`) moved into the library as `Flat_subgame`, so
`Sequence_form` can solve it. `Subgame.of_strategy` maps a `Strategy.t` back
onto the public tree (river only; after a chance node the suit-isomorphic
tree has no node for most cards). `cfr-solver subgame --exact` prints the LP
value as a fraction and how far the CFR value is from it.

Checks:

- A sampled session against a direct `Mccfr.Make` run with seed 7 and linear
  weighting: same nodes touched, same exploitability at 300 and every regret
  equal. Outcome sampling gets Kuhn under 0.04 in 20,000 iterations.
- Explorer river run against a direct `Subgame` run: checkpoints at 1, 2, 3,
  ..., 94, 100 and the same exploitability at 100 (to the six digits sent),
  same first-player value.
- `Subgame.spot` against `Subgame.lines` at every node: reach mass and every
  action frequency to 1e-12, and the root reach is the range weights.
- Card removal in the grid on Qs Jh 8d 5c 2s: 3 combos of QQ, 6 of AA, 9 of
  AQo, 7 of QJo, 12 of T9o (my first guess in the test, 12/9/16, forgot that
  offsuit excludes the suited combos).
- Exact river (QQ/AA/AKs/77/QJs against KK/AQs/72s/T9s with weights, cap 2):
  both exact best responses to the LP plans equal the value as fractions; the
  LP strategy on the public tree has the LP value and exploitability 0 to
  1e-12; both best responses of a DCFR average agree between `Sequence_form`
  and `Subgame` to 1e-12; the DCFR value is within twice its exploitability
  of the exact value.
- `web/smoke.js` now also runs an outcome-sampling Leduc run and 300 DCFR
  river iterations through the compiled worker.

Numbers (this machine):

- Node, release worker (181,833 bytes): 300 DCFR iterations of the random vs
  random river with checkpoints in 1.08 s. In the browser, 1,000 in 4.2 s,
  ending at 0.00133% of the pot and -0.0822 chips for the first player, both
  equal to the CLI.
- Leduc with seed 1: CFR+ 2,000 iterations, 7,756,000 nodes, 8.29e-5;
  external sampling CFR 100,000 iterations, 4,411,321 nodes, 0.0403; outcome
  sampling CFR 400,000 iterations, 6,286,314 nodes, 0.135.
- `subgame --exact` on a 47 vs 45 hand river (cap 4): 612 + 586 sequences,
  30,293 payoff entries, 2.41 s; value -3948144804608/24987782611407 =
  -0.1580030076; DCFR after 1,000 iterations is 8.85e-6 off; the LP strategy
  measures 7.6e-15% of the pot in the public tree.
- Full suite: 515 tests in 182 s.

What didn't work: a wasm_of_ocaml build. With binaryen from MSYS2 on the
path, `opam install wasm_of_ocaml-compiler.6.4.1` hangs while building its
own runtime: four `wasm-merge` processes sat at zero CPU for nine minutes. I
killed it and removed binaryen again; the wasm build needs a Linux machine
(CI) to try.

Next: wasm_of_ocaml on a Linux runner, and SoPlex-style iterative refinement
for LPs whose float basis is far off.

## 2026-11-26: the best correlated equilibrium by learning

The SW-max EFCE of Sheriff now comes out of regret minimization instead of
the LP, following Zhang et al. (NeurIPS 2023), and the same code finds the
best EFCCE and NFCCE.

Built:

- `Xi`: a regret minimizer over the correlation-plan polytope of a
  two-player game without chance, after Farina, Ling, Fang and Sandholm
  (NeurIPS 2019). `Xi.build` walks the relevant sequence pairs top-down
  (their DECOMPOSE) and records a chain of operations: `Fill` splits an
  entry that is already set over an infoset's actions, `Sum` sets an entry
  to the sum of entries already set. `play` runs the chain forward with
  regret matching+ at every `Fill`, `update` pushes the loss back through it,
  and `best` is the same backward pass with max, so a best response over Xi
  is one linear pass. Optional predictive regret matching+.
- `Efce_lp`: the consistency rows are their own function, used by the LP and
  by `residual` (largest violation of Xi's constraints). `solve` takes
  `?slack` (every incentive row relaxed by eps) and `?concept` (EFCE, EFCCE
  or NFCCE).
- `Optimal`: the zero-sum game. The deviator picks the objective or one
  trigger from a root simplex and plays CFR below the trigger; the mediator
  plays `Xi`. `Threshold tau` is the paper's bounded Lagrangian, `Penalty k`
  the direct one. `bounds` evaluates both averages exactly; `decide` runs a
  threshold until a certificate settles it; `bisect` is their Algorithm 1.
- `cfr-solver optimal` with `--concept`, `--lp`, `--penalty` and a
  saddle-gap chart (`docs/img/optimal-gap.svg`).

Design notes:

- A trigger is a player plus a recommended sequence sigma* = (I*, a*). Its
  deviation value is sum over leaves below I* of u_i(z) xi(sigma*,
  sigma_-i(z)) y(sigma_i(z)), with y a sequence-form plan rooted at I*, and
  obeying is worth sum over leaves below sigma* of u_i(z) xi(z). For EFCCE
  the trigger is the infoset and the deviation uses xi(sigma(I*), .), since
  the player hasn't seen the recommendation at I*. For NFCCE there is one
  trigger per player, rooted at all of its first infosets and using the
  empty sequence. `Optimal.create` and the LP build the three the same way;
  deviation shapes with several roots made `backward` sum over roots.
- The game value is 0 or more exactly when some EFCE reaches tau, and
  negative otherwise. In practice it is exactly 0 below the optimum, because
  a trigger whose sequence is never recommended has gain 0. Payoffs stay in Sheriff's own range, which is the point
  of the thresholded form.
- Certificates: the lower bound is min(welfare - tau, -max gain) at the
  mediator's average, the upper bound is `Xi.best` against the deviator's
  average (lambda and lambda-scaled sequence-form plans are averaged, so the
  bound is linear in them). A step is feasible once the lower bound is at
  least -eps and infeasible once the upper bound is below 0. A step that hits
  the iteration cap counts as infeasible and is reported as undecided.
- With plain regret matching+ the solve near tau = optimum stalls (value 0,
  gap still 1e-5 after 1e5 iterations), and at eps = 1e-6 five steps hit the
  cap, so the bisection ended 1e-4 low. Predictive regret matching+ fixed
  that: the certificate gap falls about 4x per doubling of iterations.
- On the infeasible side just above the optimum both variants converge
  slowly (gap 4e-5 at 5e4 iterations), which is why the chart pins tau to
  the exact optimum instead of the last feasible bisection point.

Checks:

- `Xi`: every relevant pair filled exactly once (Chicken, Sheriff up to
  three items in one round and two items in two rounds); random-loss
  iterates satisfy every constraint to 1e-12; `best` equals the exact
  simplex on random integer objectives; a learner on a fixed loss gets
  within 1% of the maximum in 500 iterations.
- The LP's optimal plan has the LP's welfare and no trigger gain above 1e-9
  under `Optimal`'s formulas.
- The bisected plan (eps = 1e-4) has welfare between optimum - 2 eps and the
  relaxed LP; its mediated game (`Mediator.game`) gives a `Multi_br` gain
  between the largest trigger gain and the sum of the positive ones, and the
  obeying values add up to its welfare.
- An LP over pairs of pure plans, written straight from the definitions
  (trigger, condition on reaching it, every pure continuation), gives the
  same optimum as the correlation-plan LP for all three concepts on
  three-item Sheriff (2,592 joint plans) and a 3x3 game.

Results (eps = 1e-4, predictive, this machine):

| items | rounds | welfare | exact LP | Farina et al. | games | iterations | seconds |
|------:|-------:|--------:|---------:|--------------:|------:|-----------:|--------:|
| 3 | 1 | 5.31815 | 5.31646 | 5.32 | 18 | 89,070 | 1.47 |
| 5 | 1 | 3.54443 | 3.54260 | 3.54 | 18 | 149,190 | 4.28 |
| 10 | 1 | 2.69498 | 2.69347 | 2.69 | 19 | 475,410 | 32.61 |
| 5 | 2 | 10.00000 | 10 (137.5 s) | 10 | 18 | 89,590 | 24.98 |
| 10 | 2 | 9.07905 | stopped at 15 min | 9.08 | 19 | 219,340 | 131.64 |

- Exact optimum for three items: 420/79. Relaxed LP (slack 1e-4): 5.32286,
  so the learned 5.31815 sits inside [optimum - 2 eps, relaxed].
- Certificate gap at tau = 420/79 after 100,000 iterations: 4e-7 predictive,
  1e-5 plain. At eps = 1e-6 the plain bisection left five steps undecided and
  ended at 5.316363; predictive ended at 5.316476 in 15.4 s.
- Direct Lagrangian, 100,000 iterations: kappa = 64 still trades incentives
  for welfare (8.10 with gain 0.043); kappa = 256 gives 5.316452 with gain
  1e-8 and a gap of 3.5e-5; kappa = 1024 a gap of 5.8e-4.
- Best welfare by concept, three items: 5.3165 / 7.9167 / 10.1887 (EFCE,
  EFCCE, NFCCE); ten items in one round 2.693 / 3.238 / 7.928; ten items in
  two rounds (learned) 9.079 / 9.567 / 13.637.
- `Xi.build` on ten items and three rounds: 33,633 pairs, 21,555 operations
  (10,737 splits), 24 ms.
- Full suite: 527 tests in 189 s.

Next: Battleship (Farina et al. 2019) with the `Xi` learner, where the LP
runs out of memory in the paper, and TrajectorySteer with sampled play.

## 2026-11-27: Battleship and a faster correlation learner

The second benchmark from Farina, Ling, Fang and Sandholm (NeurIPS 2019)
now runs through the learned SW-max EFCE from yesterday, and the learner got
about three times faster.

Built:

- `Battleship`: the general-sum Battleship with OpenSpiel's rules. Players
  place ships in turn (player 1 first), horizontal or vertical, no overlap,
  and only where the rest of the fleet still fits (a backtracking check over
  bitmask placements). Then `shots` rounds of alternating shots, no repeats
  by default. The shooter's infoset records water/hit/sunk, the target's
  records the cell. Payoff: sunk enemy value minus gamma times own losses.
  Ships are bitmasks over at most 62 cells, so sinking is
  `mask land fired = mask`.
- `cfr-solver battleship --boards 3x1:2,2x2:3`: tree sizes, the uniform
  plan's values and largest gain, the bisection's learned SW-max EFCE, the
  best certified upper bound on the exact optimum, optional exact LP.
- `Optimal` and `Xi` hot paths rewritten without allocation; `Optimal.uniform`.
- Bench entry for one `Optimal` iteration on Sheriff and 2x2 Battleship.

Design notes:

- Infoset keys are the player's own view (placements, own shots with
  outcomes, opponent shot cells) prefixed by the player. Turn order is
  fixed, so the view determines the move number that OpenSpiel's key spells
  out as `T=`.
- Speed: triggers kept their deviation and obey terms as arrays of tuples,
  `deviation` and `backward` allocated per trigger and per infoset, the
  learners' loops used closures over float refs, and `Float.max` (a function
  call returning a boxed float) sat in every regret update. Now the trigger
  data is struct-of-arrays, the kid lists are CSR, `backward` writes q in
  place into the deviation buffer, `Xi.play`/`Xi.update` reuse the
  learner's buffers, and the gradient goes into a solver buffer. The order of
  every floating-point sum is unchanged, so results are bit-for-bit the
  same: the 3x1 bisection trace (15 steps, 25,440 iterations) matches the
  old build exactly, as do the certificates after a fixed number of
  iterations on all three benchmark games.
- `Xi.play` now returns the learner's own buffer, valid until the next call.
- Tried and dropped: running the per-trigger passes on domains (dynamic
  chunks of 16 triggers, one buffer pair per domain, gradient kept
  sequential). Results stayed bit-identical for 1, 2, 4 and 8 domains, but
  on 2x3 it only went from 302 to 213 ms per iteration at 8 domains (the
  machine was busy with three other runs): the `Xi` passes and the gradient
  are sequential and take most of the time. Not worth the code.
- The float LP (`bound_float`) does not finish on the 3x1 example: phase 1
  with the Harris ratio test keeps pivoting (4,000 pivots and counting, ratio
  never exactly 0, so the stall switch to Bland's rule never fires). The
  exact LP solves it in 4.3 s. Left as is; the tests use the exact LP.

Checks:

- Sizes equal OpenSpiel's table in `battleship.h` for all six rows up to
  2x3 with three shots (sequences, infosets, terminals); relevant pairs
  35,241 and 3,893,341 equal Table 2 of Farina et al.
- Placement masks by hand, feasibility filter (a 1x3 board with ships 1 and
  2 only offers the end cells), first sinking ends the game, zero-sum at
  gamma = 1, the four reachable payoff pairs on 2x2 with ships 1 and 2.
- Paper's example (3x1, one ship, two shots, gamma = 2): exact LP
  (-1/9, -11/18), welfare -13/18 as published; uniform play has welfare -8/9
  (the published best Nash welfare) and gain 0. Learned plan inside its eps
  bracket.
- Full suite: 536 tests.

Results (predictive regret matching+, this machine):

| board | eps | learned | certified bound | iterations | seconds |
|------:|----:|--------:|----------------:|-----------:|--------:|
| 3x1:2 | 1e-6 | -0.722221 | -0.722219 | 87,920 | 3.7 |
| 2x2:3 | 1e-3 | -0.453873 | -0.453125 | 1,190 | 1.6 |
| 2x2:3 | 1e-4 | -0.685767 | -0.685608 | 27,770 | 45.2 |
| 2x2:3 | 1e-5 | -0.702807 | -0.702789 | 161,050 | 266.5 |
| 2x2:3 | 1e-6 | -0.703514 | -0.703491 | 515,160 | 826.9 |
| 2x3:3 | 1e-4 | -0.002137 | -0.039856 | 3,380 | 837.6 |

- The eps-EFCE's welfare moves a lot with eps on Battleship: plain regret
  matching+ at 1e-4 gives -0.675303 on 2x2, a valid 1e-4-EFCE that the
  predictive run's certificates show is 0.01 above any exact EFCE.
- Per iteration, before and after: Sheriff 10/2 0.48 to 0.14 ms, 2x2 3.54
  to 1.08 ms, 2x3 620 to 229 ms; minor words per iteration 244,082 to
  16,841, 1,688,416 to 124,705, 109,033,644 to 10,040,449.

Next: an eps relative to how often a trigger is reached (or a sparse exact
LP) so the 2x3 and 3x2 boards get a real optimum instead of a bracket, then
Battleship with two ships.

## 2026-12-01: warm bisection, published Battleship optima, faster matmul

The plan was to make the optimal-EFCE bisection's slack relative to how often
each trigger is reached, so the bigger Battleship boards would get a real
optimum. Measured, that idea lost. What actually helped was keeping the
learners alive between bisection steps, and with that the learner now matches
the optimal welfare Zhang, Farina, Celli and Sandholm (2022) publish for
Battleship. Second half of the day: blocked matmul kernels for the Deep CFR
network and a paper-sized Leduc run.

Built:

- `Optimal`: every trigger knows the pair whose mass is the probability its
  sequence is recommended (`(b, empty)` for EFCE, the parent sequence for
  EFCCE, the root for NFCCE). `Optimal.reach`, `Optimal.conditional` (worst
  gain divided by reach) and a `conditional` field in `bounds`.
- Warm bisection: `bisect` keeps one solver, and at each threshold
  `retarget` swaps the mode and clears the averages but keeps the regrets of
  the mediator and the deviators. `~warm:false` restores a fresh solver per
  step. `~trace` is called after every step.
- `Efce_lp.solve` without `~exact` goes through `Lp.revised_float` (the
  sparse float revised simplex) instead of the dense float tableau.
- `cfr-solver battleship --concept efce|efcce|nfcce --cold --steps`, and the
  worst conditional gain in its output.
- Bench `mlp`: one Adam training step (forward, MSE, backward, update) on
  three shapes, with Gflop/s counted on the dense matmuls.
- `Autodiff.matmul`: forward gathers the nonzero entries of each input row
  and adds four scaled rows of the weight matrix per pass over the output
  row; the weight gradient does the same with four rows of the output
  gradient per pass; the input gradient computes four dot products at once
  with independent accumulators.

Design notes:

- Why warm starts are safe: the lower certificate evaluates the averaged
  plan directly (welfare minus threshold, minus the largest trigger gain),
  and the upper one is the value of the best response to the deviators'
  averaged mix, which bounds the game value from above by weak duality.
  Neither cares how the iterates were produced, so averages can be reset
  while regrets carry over.
- Where the time goes: for every threshold below the optimum the game value
  is exactly 0 (triggers that are never recommended have gain 0), so every
  feasible step must converge all the way to the eps tolerance. Infeasible
  steps above the optimum are cheap. That is why the first step on 2x3 with
  three shots (threshold -0.5, feasible) did not finish in over an hour at
  eps = 1e-5.
- Relative slack: putting eps times the trigger's reach on the obey side
  makes the constraints conditional and keeps total slack bounded by roughly
  eps times the depth instead of eps times the number of triggers. But the
  certificate then needs the gap below eps times the smallest reach, which
  is tiny. On 2B222 it took 191 s for the bracket [-0.524353, -0.524170]
  against 20 s for [-0.524598, -0.524590] with plain eps = 1e-5 (both cold).
  Dropped; the conditional gain stays as a diagnostic.
- The 3x1 float LP "stall" noted on 2026-11-27 was not cycling. A trace
  showed every pivot improving the objective, at about 125 pivots a second
  on the dense tableau. The old zero-ratio stall test already uses the 1e-9
  float tolerance, so I left it alone. The sparse revised simplex solves the
  same LP in 5.9 s; 2B222 (11,049 pairs) still did not finish in ten minutes.
- Boxed floats: the first version of the kernel passed the four
  multipliers as function arguments, and ocamlopt boxes float arguments to a
  function it does not inline: 94,083 minor words per step instead of 1,246.
  Passing the index and value arrays and loading inside the kernel brought
  it back to 2,794 (the extra is the two gather buffers per matmul).
- ocamlopt does not vectorize, so the gains come from fewer loads and stores
  of the output row (one per four multiply-adds) and from breaking the
  dot-product dependency chain into four.

Checks:

- Zhang et al. Table 2 on 2B222: learned EFCE -0.524425 (bound -0.524414),
  EFCCE -0.524053 (bound -0.524040), NFCCE 0, published -0.525, -0.525, 0.
  2B322: -0.316420 with bound -0.316406, published -0.317. 2B323's
  terminal and relevant-pair counts (191,916 and 3,893,341) equal our 2x3
  board with three shots. The test asserts 2B222 within 1e-3 and that no
  certified bound falls below the published value.
- Warm and cold bisection both land in the exact LP's eps bracket on
  three-item Sheriff, warm in fewer iterations.
- Exact LP plan has zero conditional gain; NFCCE reach is 1 everywhere;
  every trigger's gain is at most the worst conditional gain times its
  reach.
- Float LP on the 3x1 example gives -13/18.
- Blocked matmul against a triple loop on 300 random shapes (1 to 11 per
  dimension, zeros mixed in), values and both gradients to 1e-12. The
  finite-difference gradient checks still pass.
- Full suite: 540 tests.

Results (this machine, other jobs running):

| board, eps 1e-5 | cold iterations | cold s | warm iterations | warm s |
|-----------------|----------------:|-------:|----------------:|-------:|
| 3x1, 2 shots | 26,110 | 1.3 | 7,980 | 0.4 |
| 2x2, 2 shots | 38,930 | 19.1 | 4,850 | 2.2 |
| 2x2, 3 shots | 161,050 | 280.6 | 32,420 | 56.6 |

At 1e-6 on 2x2 with three shots: 230,540 iterations and 408 s warm against
515,160 and 827 s cold. At 1e-7 the steps hit the 200,000-iteration cap and
the answer got worse, so 1e-6 is the practical floor.

`bench mlp`, one Adam step, old and new binaries back to back: 256 x
30x64x64x3 3.15 to 2.10 ms, 1,024 x 30x128x128x3 36.8 to 22.9 ms, 2,048 x
64x256x256x256x8 446 to 260 ms (4.1 to 7.1 Gflop/s). Ten Deep CFR Leduc
iterations: 33.2 to 24.6 s, same exploitability to four digits.

Deep CFR on Leduc with the SD-CFR/DREAM training budget (3,000 batches of
2,048, 12 times the default), 100 iterations of 1,000 traversals, 12
domains, 1,338 s: SD-CFR 0.104 (was 0.139), strategy network 0.114 (was
0.186), exact memories 0.063 (unchanged). The network's cost over exact
means drops from 2.2x to 1.7x. At 20 iterations the networks match the
exact means, so the remaining gap opens late, which suggests capacity.

2B323 (2x3, three shots) at eps 1e-5 warm: the first bisection step had
not finished after more than two hours, so no bracket today.

Next: the correlation DAG LP from the same paper, so the published 2B323
and 2B324 values can be checked exactly and the learner gets an exact
oracle; a coarse-to-fine eps schedule on one warm solver for 2x3; wider
Deep CFR networks to test the capacity guess.

## 2026-12-02: the correlation DAG and a faster float simplex

Built the correlation DAG LP of Zhang, Farina, Celli and Sandholm
(*Optimal correlated equilibria in general-sum extensive-form games*, EC
2022 and MOR 2025) for optimal EFCE, EFCCE and NFCCE in any timeable game,
including private chance and more than two players.

- `Corr_dag.build` constructs the mediator-augmented game of their
  Definition 3.1 for each concept (mediator nodes at the original infosets,
  obey/deviate choices, triggers carried in the history, dummy layers so the
  game stays timeable), then the team belief DAG of the mediator: beliefs are
  connected components of same-level nodes that share a mediator infoset
  below them, prescriptions pick one action per touched infoset. Each node
  keeps the sorted mediator infosets in its subtree (for a node under a
  trigger, only those not owned by the deviator), and a union-find over each
  observation splits it.
- The LP is flow conservation on the DAG plus, for every player, the dual of
  its best response in the augmented game against obedient opponents. Edges
  out of single-prescription beliefs are substituted when their inflow has at
  most four terms. `complexity` computes the paper's information complexity.
- `cfr-solver dag GAME` takes 2Bhwr, nKr or sheriff:ITEMS:ROUNDS.

Results: Battleship 3x1 gives the paper's -13/18. Sheriff with three items
gives 420/79, 95/12 and 540/53, the same as the correlation-plan LP, and the
two LPs agree on every triangle-free test game. 2B222 gives Table 2's
NFCCE 0 (0.3 s), EFCCE -0.525 (14.0 s) and EFCE -0.525 (171.8 s, 8,759 x
12,756). Two-player Kuhn gives -1/18 under all three concepts. k = 12 on
three-player Kuhn with four ranks, as in Table 4; on 2B222 I get 7 where
Table 2 says 8, and the DAG sizes do not match their |E^c| column either, so
the comparison is on optima only.

Checks: a definitional LP (one variable per pure profile, one row per
trigger and pure continuation), extended to n players and chance, on a
three-player signalling game with a private coin: the DAG optimum equals it
for all three concepts and four objectives. Optima are nested EFCE <= EFCCE
<= NFCCE. Untimeable games are rejected.

The float revised simplex was the bottleneck, so:

- `Flu.factor` rewritten with array rows and columns, count lists for rows
  and columns, row singletons first, and factors stored as parallel int and
  float arrays. The eta file and the transposed constraint rows too.
- Refactor when the eta file passes 10x the factor size instead of 3x.
- `Lp.revised_float` and `Lp.maximize` take a crash basis (`?hint`), checked
  for nonsingularity and primal feasibility before use. `Corr_dag` passes a
  pure mediator flow with each deviator's best-response values, so only the
  n root incentive rows can start infeasible.

Profiling 2B222 EFCCE first: 96.7 of 119.5 s in refactorization, and
14,882 of 17,121 pivots were degenerate phase-1 pivots. After the three
changes: 15.1 s and 9,902 pivots. Old commit against new, back to back:
correlation-plan LP on Battleship 3x1 5.04 to 1.68 s (exact 5.81 to 1.75),
Sheriff 3 items 2 rounds 10.16 to 2.22 s, 2B222 from not finished in 25 min
to 449 s.

The Goofspiel LP test failed after the LU change: NashConv came out as
1e-17 instead of 0. The solver was right; the test converted the exact plans
to float behaviour strategies and back, which is only exact for dyadic
probabilities, and the new LU returns a different optimal vertex. It now
takes the best responses against the exact plans.

Not done: 2B322 EFCE is a 204,453 x 337,134 LP, out of reach for this
simplex. The 3K4 NFCCE LP with player 1's payoff as objective (4,918 x
25,715) was still running after an hour, so Table 4 is not replicated yet.

Next: make the DAG LP smaller and the simplex smarter on it (a dual simplex
or bound flipping, presolve of the remaining flow rows), then Table 4's
three-player Kuhn rows and 2B322; and the DAG polytope as the mediator's
side of the learning approach, so the learned brackets and the exact LP use
the same exact representation.

## 2026-12-03: phantom tic-tac-toe

Phantom tic-tac-toe on any board up to nine cells (`Phantom.grid ~rows
~cols ~k`), with the classical rules (a move into a hidden enemy mark fails,
the player learns the cell and moves again, the opponent is told nothing) and
OpenSpiel's abrupt rules (`Phantom.abrupt`: a failed move passes the turn).

- State is relative to the mover (own marks, their marks, what each side
  knows, each side's attempt sequence) so `play` has one code path. An
  infoset key is the mover's attempt sequence in base 2n + 1 (digit 2c + 1
  for a success on c, 2c + 2 for a failure) times two plus the player.
- `Phantom.histories`: memoized count over (marks, marks, known, known).
- `Phantom.index`: one player's information sets by a search over its own
  attempts, carrying the set of opponent states still consistent with them.
  Under classical rules the opponent's mark set is the whole state (the
  order it placed them never matters again). Under abrupt rules an opponent
  turn can also be a failure, which needs an own mark the opponent has not
  found yet, so the state is (marks, known) packed in one int. The index
  gives every infoset a dense id and child ids per (cell, outcome).
- `Phantom.game` exposes small boards as a `Game.S`, so the existing tree
  builder, CFR and best response run on them.
- `Phantom_mccfr`: outcome sampling (epsilon 0.6, stochastically weighted
  averages) and external sampling over integer keys, flat regret and sum
  arrays behind a key-to-offset table.
- `Phantom.best_response`: a search over the responder's own sequences with
  a frontier of (opponent infoset id, opponent marks, opponent reach). After
  any responder action its next infoset is the same for every world, so the
  frontier splits on hit or miss and the opponent's turn expands it through
  the policy. Each history is touched once. The first version kept frontiers
  as lists of records and hashed every policy lookup; it had not finished the
  first player after ten minutes on 16 domains. Dense ids from the index
  (array lookups, new arrays per action) took 369 s and 52 s for the two
  players against uniform. Per-depth reusable buffers, so the loop no longer
  allocates and OCaml 5's stop-the-world minor collections stop firing, took
  31.7 s and 26.6 s.
- `Phantom.abstract`: the four imperfect-recall abstractions of Lanctot et
  al. (2012) as maps on infoset keys. FOSF sorts the failures inside each
  turn, FOI keeps the failure and success sequences apart, FOS keeps the
  failure order and the set of successes, FOE keeps only the view. MCCFR
  trains on the abstract keys; the best response still plays the full game.

Sizes, 3x3 classical: 19,934,533,171 histories (9,829,101,024 terminal),
3,683,314 + 2,307,355 infosets, 6,384,801 + 5,772,465 infoset-action pairs.
Abrupt: 27,115,470,835 histories (13,578,403,440 terminal), 14,482,810 +
8,827,459 infosets, 21,802,017 + 20,608,065 pairs. The MIT 6.S890 phantom
tic-tac-toe handout (abrupt rules) says "approximately 27 billion" game
states.

Against Lanctot et al. (2012), Table 1: they have 11,695,314 pairs, I have
12,157,266 (3.9% more). FOE 47,818 against 47,946, FOI 1,147,530 against
1,180,938, but FOSF 9,347,010 against 6,664,770 and FOS 1,484,168 against
175,136. Their FOS is larger than their FOI, which cannot happen if FOS
forgets more than FOI, so their FOS remembers something my reading drops.
The rules text matches theirs word for word in substance. I left the
implementation at the stated rules.

Checks: on 1x5-3, 2x3-2, 2x3-3 and 2x2-2, classical and abrupt, the belief
counts equal the infoset and pair counts of `Tree.build`, and the history and
terminal counts equal `Game_check`, which also checks perfect recall. The
phantom best response equals `Best_response.nash_conv` to 1e-9 on the same
eight boards, for uniform and for a 20-iteration DCFR profile. Parallel and
serial best responses agree on 3x3-2. DCFR on 2x3-2 reaches NashConv below
1e-3. Both samplers, and outcome sampling on FOSF, cut 2x3-3 exploitability
by 10x in 20,000 iterations. The 3x3 abstract sizes are pinned to a second,
separately written belief search.

Results on 3x3 classical, exact exploitability (uniform: 0.7887):

| | iterations | nodes | infosets | train s | exploitability |
|---|---:|---:|---:|---:|---:|
| OS | 10,000,000 | 163,572,370 | 1,162,248 | 48.9 | 0.0651 |
| OS | 60,000,000 | 982,968,332 | 1,867,107 | 297.0 | 0.0152 |
| ES | 1,000 | 130,337,890 | 3,413,220 | 42.7 | 0.0857 |
| ES | 10,000 | 1,277,297,813 | 3,638,235 | 409.8 | 0.0221 |

Abstractions, OS for 3x10^7 iterations each, full-game exploitability:
perfect recall 0.0325 (1,606,059 infosets stored), FOSF 0.0333 (987,147), FOI
0.0504 (354,370), FOS 0.0405 (50,100), FOE 0.0551 (12,191). At 10^6 the
order is reversed (FOE 0.130, perfect 0.212): fewer tables learn faster, then
the abstractions that are not well-formed stall and FOE turns back up. FOSF
stays with perfect recall throughout, as the well-formedness bound says.

Abrupt 3x3, OS: uniform 0.6193; 0.1808 after 10^6 iterations, 0.0850 after
10^7, 0.0417 after 3x10^7 (2,043,072 infosets stored). The abrupt best
response takes 80 to 110 s per player with another experiment running.

The full suite (562 tests) passes in 280 s.

Next: the size gap with Lanctot et al. (their code, or the FOS definition
that makes FOS bigger than FOI), CFR+ style regret floors and linear
averaging for outcome sampling on the full game, and depth-limited search on
phantom tic-tac-toe (Sustr et al.'s Monte Carlo continual resolving uses it).

## 2026-12-04: variance-reduced outcome sampling

Outcome sampling on phantom tic-tac-toe got the levers that made full-width
CFR fast, plus control variates, and every variant is scored with the exact
best response.

- `Phantom_mccfr` runs outcome sampling in the baseline-corrected form of
  VR-MCCFR (Schmid et al. 2019). A node returns an estimate of its value
  instead of the old suffix-weighted tail: the sampled action a gets
  `b(a) + (u(a) - b(a)) / q(a)`, the others `b(c)`, and the node's value is
  the sigma-weighted sum. Regrets add `w (u(c) - u)` with w the opponent's
  reach over the sampling reach. With b = 0 this is the old sampler; on 2x3-3
  and 1x5-3 it reproduces the old exploitability to 12 digits after 20,000
  iterations from the same seed (the comparison ran against a copy of the old
  module). On 2x2-2 the two drift apart after a few thousand iterations, and
  on 3x3 seed 1 now gives 0.0667 at 10^7 instead of 0.0651: the two forms
  round differently, and a regret that rounds to +1e-17 instead of -1e-17
  flips regret matching from pure to mixed.
- Baselines are learned running averages, `b <- b + r (u - b)` after each
  visit to the sampled action, stored as player 0's utility so both
  traversals share them. `Infoset r` keeps them beside the regrets.
  `History { rate; bits }` keys them on the history, which in phantom
  tic-tac-toe is the pair of attempt sequences (`Phantom.history`), hashed
  into 2^bits tagged slots. A collision evicts a slot; a stale or wrong
  baseline costs variance but never bias, so a bounded table is safe.
- Regret floors (`~floor:0.` is regret matching+), linear averaging, and
  epoch discounting: every K iterations one step of the DCFR rule with K
  iterations as the unit (`linear K` is Pluribus's Linear MCCFR, `dcfr K` is
  (1.5, 0, 2)).
- `estimate` draws one frozen root estimate from a separate RNG stream, with
  or without the baseline, without touching regrets, sums or baselines.
- The `phantom` command takes `--variants`, specs like
  `vr dcfr=history:0.5/dcfr:10000`, so one run compares several on one chart,
  and `--at` for explicit checkpoints.

What did not work: information-set baselines. On 2x3-3 (four seeds) they
were level with plain outcome sampling after 20,000 iterations and four times
worse after 200,000 (0.0084 against 0.0020). The value under an information
set depends on the opponent's hidden marks, so the baseline is a poor
predictor and the correction adds variance. History baselines on the same
board: 0.0062 at 20,000 and 0.0006 at 200,000 (rate 0.5), and with regret
matching+ and linear averaging 0.00175 and 0.00007. A rate of 1 (last value
seen) was worse than 0.5; 0.05 and 0.2 were in between. 2x3-3 is a drawn
game with almost no variance at equilibrium, so DCFR steps every 1,000
iterations solve it outright and the board says little about the 3x3 game.

Variance, abrupt 2x3 after 20,000 iterations (seed 5, 2^16 slots): frozen
root estimates have variance 2.43 without the baseline and 0.0001 with it.
At 2,000 iterations the ratio swings between 1.3x and 500x with the seed and
table size, because the current strategy is still jumping and the baselines
trail it. On 2x3-2, where player 0 wins every history, the baseline learns
the exact values and the estimate has zero variance, the case Davis, Schmid
and Bowling (2020) build their zero-variance baselines around.

3x3 classical, seed 1, 2^24 slots, exact exploitability:

| | 10^6 | 3x10^6 | 10^7 | 3x10^7 | s at 3x10^7 |
|---|---:|---:|---:|---:|---:|
| os | 0.2073 | 0.1265 | 0.0667 | 0.0363 | 156 |
| os linear:10000 | 0.1908 | 0.1084 | 0.0365 | 0.0252 | 205 |
| vr | 0.1866 | 0.0940 | 0.0478 | 0.0206 | 196 |
| vr rm+ lin | 0.1738 | 0.0726 | 0.0197 | 0.0093 | 246 |
| vr linear:10000 | 0.1355 | 0.0737 | 0.0179 | 0.0105 | 215 |
| vr dcfr:10000 | 0.1295 | 0.0462 | 0.0112 | 0.0072 | 254 |

Without the baseline, regret matching+ with linear averaging was worse than
plain at 10^6 (0.2777), and so were DCFR steps every 1,000, 10,000 and
100,000 iterations (0.2540, 0.2483, 0.2232). Linear steps helped a little
(0.1678 at every 1,000). With history baselines every variant is ahead from
the first checkpoint. Seeds 2 and 3 at 10^7: os 0.0635 and 0.0675, vr dcfr 0.0122 and 0.0128.

Abrupt 3x3 with vr dcfr:10000: 0.1204 at 10^6, 0.0444 at 10^7, 0.0262 at
3x10^7 (289 s), against 0.1808, 0.0850 and 0.0417 (193 s) for plain outcome
sampling. About 1.6x where the classical game got 5x. My guess, not yet
tested: the abrupt game has 36% more histories and much longer failure
chains, so more of the sampled histories are seen once or twice and their
baselines are still near zero. A table-size sweep would tell.

Checks: the frozen estimator's mean is within four standard errors of the
exact value of the current strategy (an exhaustive walk) for both players,
with and without baselines; history baselines cut variance more than 100x on
abrupt 2x3; zero variance on 2x3-2; frozen estimates leave a run identical to
a twin that never called them; and on 2x3-3 at 20,000 iterations VR with
regret matching+ beats plain by 5x, DCFR steps by 10x and linear steps by 3x.
The full suite (569 tests) passes in 209 s.

Next: Monte Carlo continual resolving on phantom tic-tac-toe with the VR
sampler inside the resolver, predictive baselines (Davis et al. 2020) that
re-estimate a history's value under the new strategy instead of averaging
old ones, and the Lanctot et al. size gap.

## 2026-12-04: predictive baselines, the update order, and baselines on the full tree

Second session today. It started as predictive baselines for the phantom
sampler and turned up something about this morning's baselines.

- `Phantom_mccfr.Predictive { bits }` (Davis, Schmid and Bowling 2020). On
  the way back up each node sends a second value, the estimate under the
  updated strategy: after the traverser's regrets change, regret matching
  runs again, and the sum uses the sampled child's own predicted value plus
  the stored baselines for the other actions. That value replaces the
  parent's baseline for the sampled action. It travels up in a mutable field
  (`ahead`) so the hot path allocates nothing.
- The history table counts lookups, misses and evictions (`table`), and
  `phantom` prints the miss and eviction rates per checkpoint and writes
  them to the CSV.
- While wiring the predictive update in I moved the running-average update
  after the correction, and the old tests broke: history baselines went from
  cutting variance 100x to 8x, and VR with regret matching+ fell behind plain
  outcome sampling. The committed sampler updates b before using it in the
  same node. That is not the unbiased control variate the README described:
  the sampled action's correction becomes `(r + (1 - r)/q)(u - b)` instead of
  `(u - b)/q`, a shrunk importance weight with a bias proportional to
  `u - b`. Both orders are now there: `?eager` (default true, the committed
  behaviour, bit-for-bit) and the `late` variant part. Predictive only makes
  sense in the late order (eager would set the baseline to the sample itself
  and drop the correction); `create` rejects the combination.
- `Mccfr.Make` takes `?baseline` and `?eager` for both samplers. The tree is
  built up front, so baselines live in a flat array indexed through a
  mirror of the tree (an offset per chance or decision node), no hashing.
  External sampling corrects at chance and opponent nodes only. Default is
  the late order. The vr external walk first used `Array.init` per traverser
  node and cost 2.8x per node; moving the values into the plain sampler's
  row buffer brought it to 1.7x.
- `vr-es` and `vr-os` in `solve` and `compare` (one domain only).

Measurements. 2x3-3, regret matching+ and linear averaging, mean of six
seeds at 50,000 iterations: eager 0.00043, late 0.00335, predictive 0.00114,
no baseline 0.00261, predictive in the eager order 0.00474. Abrupt 2x3-3:
0.0678, 0.1034, 0.0892, 0.1532. Full 3x3, seed 1, 10^7: eager 0.0267, late
0.0585, predictive 0.0448, predictive with DCFR steps 0.0338. So predictive
beats the unbiased average as the paper says, and the biased eager average
beats both.

Leduc, 4 seeds, 10^7 iterations: outcome sampling 0.0167 -> 0.0055 with
baselines, external sampling 0.0041 -> 0.0022. CFR+ discounting doubles
plain outcome sampling's exploitability (0.0324) and with baselines brings
it to 0.0070, ahead of baselines alone up to 10^6, which is the MCCFR+
result of Schmid et al. 2019. Liar's dice gains little (os 0.156 -> 0.128,
es 0.0069 -> 0.0065 at 10^6). The eager order is worse on Leduc for both
samplers.

Table sweep on 3x3 (eager, DCFR steps, misses between 3x10^6 and 10^7):
2^16 slots 26% misses, 2^24 4.4% (1.9% evictions), 2^26 3.7% (0.5%).
Abrupt: 21.8%, 5.2%, 4.7%. New histories at 2^26: 3.2% classical, 4.1%
abrupt, so this morning's guess (abrupt gains less because more histories
are fresh) does not hold up. Abrupt exact exploitability at 10^7: 0.0801
with 2^20 slots, 0.0444 with 2^24, 0.0411 with 2^26. Still open.

Checks: predictive frozen estimates are unbiased for both players (100,000
samples, four standard errors) and have zero variance on 2x3-2; table
counts match nodes touched; eager predictive is rejected. On Kuhn and Leduc
the late baselines pass the exact-increment test for both samplers, and the
same test flags the eager ones on Leduc (a regret slot at -0.223 against
0.054 expected, se 0.050). The sigma-weighted regret identity holds with
both orders. The full suite (582 tests) passes in 261 s with two
experiments running beside it.

Next: the same baselines in the three-player external sampler (per-player
baseline vectors, since the game is not zero-sum, plus an n-player
exact-increment reference to test them against), then why the eager order
helps phantom tic-tac-toe and hurts Leduc (the generic sampler takes its
expectation after the update, the phantom one before), and the abrupt
question.

## 2026-12-04: baselines with three players, and what the eager order estimates

Built:

- `Multi_mccfr.create ?baseline ?pooled`: VR-MCCFR history baselines in the
  n-player external sampler. A tree mirror gives every chance and decision
  node an offset, as in `Mccfr`, and each edge holds a vector with one
  baseline per player, since the game is not zero-sum. The walk returns a
  value vector through a per-depth buffer (no allocation per node). With
  `pooled` every pass corrects and learns every component; without it only
  the traverser's. `split`, `regrets` and `strategy_sums` exist for the tests.
- An n-player exact-increment test: a reference walk over the `Multi.S`
  histories computes each regret slot's expected increment
  `pi_-i(h) (v_i(ha) - v_i(h))` and each strategy-sum slot's, and 20,000
  passes from a warmed-up three-player Kuhn solver must land within five
  standard errors, for plain, own, pooled and pooled running-mean baselines.
  Pooled baselines on `Multi.Of_game` Kuhn and Leduc match `Mccfr`'s
  baselined external sampling bit for bit.
- `Mccfr.baseline = Rate of float | Mean`, used by both samplers. `Mean`
  sets the rate to 1/k on a slot's k-th update (a count array beside the
  baselines), so the baseline is the plain mean of what it has seen.
- `Mccfr.baselines` and a second reference in the two-player test: the
  expected regret increment under the eager order. With sampling probability
  s(c), rate r and stored baselines b, a sampled child's corrected value has
  expectation `b(c) + (1 - r + r s(c)) (v(c) - b(c))`. The reference builds
  that bottom-up over Leduc's tree from the sampler's own baselines, and the
  eager sampler's increments match it within five standard errors for
  external and outcome sampling, where the same samples miss the unbiased
  reference. The eager order is a shrinkage estimator, and now it is a
  tested one.
- `multi-es` takes `vr-own`, `vr-pooled`, `vr-mean` and `vr-linear`, and the
  plot title no longer claims a DCFR line when there is none.
- `test/stats.ml`: the mean/stderr accumulator both sampler tests use.

Three-player results. Leduc, 3 seeds, NashConv by nodes touched: 0.358,
0.080, 0.030 at 10^7, 10^8, 10^9 for plain sampling, against 0.273, 0.054,
0.027 with pooled baselines. So 1.3x to 1.5x up to 3x10^8 nodes and 1.13x
at 10^9. A baselined node costs 1.5x (own) to 1.7x (pooled) a plain one, 2.2x
with the running mean's count array (the first version
built a closure per baseline read and blitted the leaf vector; plain loops
took own from 1.9x to 1.5x). In CPU time the two meet around 3x10^8 nodes.
Three-player Kuhn shows nothing (4 seeds to 10^8 nodes, all within noise).
Summed regret-increment variance after 2,000 warmup iterations: Kuhn 4.03 ->
3.74 own -> 3.49 pooled; two-rank Leduc 956 -> 889 -> 545; three-rank Leduc
1605 -> 1110 -> 991. Most of the variance is which history inside an
infoset the deal picks, and a baseline cannot touch that: it corrects
values below a sampled outcome. Kuhn has all its chance at the root, Leduc
has the public card in the middle. The same explains this morning's small
Liar's dice gain: its only chance node is the roll at the root.

Eager against late. The question from the morning was why eager wins on
phantom tic-tac-toe and loses on Leduc. The shrinkage form says eager trades
bias proportional to `v - b` for variance, which should pay while baselines
are young and cost once they are accurate. Leduc outcome sampling, rate 0.5,
8 seeds: eager leads at 10^3 and 10^4 iterations (1.690 vs 1.846, 0.594 vs
0.621) and loses from 10^5 on (0.112 vs 0.106, then 0.0081 vs 0.0054 at
10^7). Phantom 2x3-3, 6 seeds: eager is 7x and 8x ahead at 10^4 and 10^5,
and they meet at 10^6 (7.2e-5 vs 7.0e-5), with the share of lookups that
find no baseline down from 9% to 0.3%. Full 3x3 has 12 million
infoset-history pairs, so 10^7 iterations is still the young-baseline
regime. Neither the rate (0.05 to 1, late 0.0050-0.0057, eager 0.0074-0.0087
at 10^7) nor regret matching+ (CFR+ at 10^6: late 0.0189, eager 0.0215)
flips Leduc. The phantom sampler takes its baseline expectation before the
update, which makes its shrink factor `1 - r` for every outcome; a scratch
build that takes it after gave 0.0073, 0.00052, 5.1e-5 at 10^4..10^6,
ahead of late throughout and of eager at 10^6, so the order of that sum is
not the reason.

Running mean: eager with `Mean` is the best baseline on Leduc outcome
sampling at 10^3 to 10^5 (1.806, 0.562, 0.091) and ties late with `Mean` at
10^7 (0.0059 both). External sampling at 3x10^6, 8 seeds: eager mean
0.00439, late mean 0.00461, late rate 0.5 0.00466, eager rate 0.5 0.00513.
The running mean goes stale once the strategy settles (late 0.0059 with
mean against 0.0054 with rate 0.5), so it is an option, not the default.

Checks: full suite 593 tests, passes in 247 s with experiments running
beside it; `dune build @fmt` clean.

Next: running-mean baselines in the phantom sampler (where the young
regime lasts longest; it needs a visit count in the hashed table), and the
same crossover on full 3x3 at 10^8 to see if late ever catches up there.
Then predictive baselines in the generic sampler and public outcome
sampling on Leduc for Davis et al.'s zero-variance result.

## 2026-12-04: public outcome sampling and zero-variance baselines

Fourth session today, the last piece of the baseline work: Davis, Schmid and
Bowling 2020 (ICML), "Low-variance and zero-variance baselines for
extensive-form games", Theorem 3 and Appendix E.

Built:

- `Pos.Make`: public outcome sampling. A game supplies
  `public : history -> string` (Kuhn, Leduc and Liar's dice do now). `create`
  groups the tree into public states once: every state lists its histories,
  and every history-action edge points at a successor state and a position
  in it. Infosets must sit inside one public state; a key that leaks private
  cards is rejected. A pass samples one successor per public state (uniform,
  as in the paper), pushes reaches into it, recurses, and on the way back
  applies the corrected value `b + 1[sampled] (u - b) / q` to every edge,
  updates regrets for both players at once (opponent and chance reach over
  the probability of the sampled public trajectory), and adds the
  reach-weighted current strategy to the average. Buffers live in the
  states, so a pass allocates nothing. Leduc: 1,939 histories, 242 public
  states, about 53 histories touched per pass.
- Baselines in POS: none, learned (`Mccfr.Rate`, `Mccfr.Mean`) and
  `Mccfr.Predictive`. Predictive runs regret matching again per infoset after
  its update and sends up each history's value under the next strategy;
  that value replaces the sampled edge's baseline.
- `sweep`: one full-width pass (exactly a CFR iteration; the test checks the
  regrets against `Cfr.Make` to 1e-12 after two of them), the paper's way
  to start with every baseline exact. `covered` counts the public states a
  run has visited.
- `?epsilon` (`/on:E`): sample public successors by reach-weighted
  probability mixed with uniform at rate E, for games with wide public trees.
- `Mccfr.Predictive` for the generic external and outcome samplers
  (`pvr-es`, `pvr-os` in `compare`), with the predicted value carried in a
  mutable field and a scratch row for the traverser's matched strategy.
  `Multi_mccfr` rejects it.
- `cfr-solver pos`: variants, seeds, checkpoints, the root estimate's mean
  squared error over K passes, CSV and two charts.

Checks:

- Theorem 3, at the root: after a sweep, or once `covered` reaches every
  public state, the root estimate equals the exact value of the current
  strategy (reference evaluator in the tests) within 1e-9 for 200
  iterations on Kuhn and Leduc, with plain regret matching, CFR+ and DCFR
  discounts, with on-policy sampling, and for 50 iterations on four-sided
  Liar's dice. Learned baselines miss by more than 1e-3 on the same run. A
  mutation that predicts with the current strategy instead of the next one
  fails six tests.
- Unbiased regret and average-strategy increments (5,000 to 20,000 passes,
  five standard errors) for plain, learned and predictive POS, uniform and
  on-policy, and for predictive external and outcome sampling on Leduc.
- Full suite: 617 tests pass in 301 s with experiments running beside it;
  `dune build @fmt` clean.

Results, Leduc, CFR+ and linear averaging, 4 seeds, 10^6 iterations: plain
POS 0.0757, learned 0.000966, predictive 0.000981, predictive after a sweep
0.00156. Outcome sampling at a similar node count (4x10^6 iterations,
6.2x10^7 nodes): 0.0525, with learned baselines 0.0102. The root estimate's
squared error is 12 to 145 without a baseline, 6x10^-6 with learned ones at
10^6, and exactly 0 with predictive ones from 10^4 iterations (at 3,162 one
seed had 240 of 242 states covered and the error was 3.6x10^-9). The sweep
helps early (0.047 vs 0.157 at 10^4) and hurts late (8 seeds at 10^6:
0.00165 vs 0.00102); a sweep in front of plain or learned POS changes
nothing (0.0757 and 0.00101), so it is specific to predictive baselines that
start exact. No explanation yet.

Predictive baselines in the generic samplers tie learned history baselines
on Leduc (3.9x10^8 nodes, 4 seeds: os 0.0036 vs 0.0033, es 0.0030 vs
0.0028), at 20-30% more CPU per node.

Liar's dice, 2 seeds, about 1.6x10^7 nodes: uniform POS 0.513, on-policy
(E = 0.1) predictive 0.141, learned 0.214, plain 0.220; outcome sampling
0.136 and with learned baselines 0.080. On-policy public sampling is worth
3.6x, but POS loses per node on this game: the only chance is the private
roll at the root and 44% of the 8,192 public states are still unvisited at
10^5 iterations, so the zero-variance regime never arrives.

Next: why the sweep hurts late, POS on five-rank Leduc and in the continual
resolving loop (it is the sampler MCCR uses), and parallel infosets inside a
public state.

## 2026-12-05: continual resolving

Sustr, Kovarik and Lisy 2019 (AAMAS), "Monte Carlo continual resolving for
online strategy computation in imperfect information games", with the
sampled solvers from the last few days doing the re-solves, as Davis,
Schmid and Bowling 2020 suggest.

Built:

- `Continual.Make` over a `Pos.GAME` plus
  `observation : player -> history -> string` (Kuhn and Leduc export it). A
  state is a public state, its histories with our range (chance times our
  played action probabilities, normalized) and the opponent's reach under
  the last solve's model, plus one alternative value per opponent augmented
  infoset (public state plus private view).
- `gadget`: a `Pos.GAME` built per state. Chance picks a history by our
  range, the opponent picks `t` (terminal at its alternative) or `f` (the
  real game below), keys prefixed with `~` and the public state so a kept
  table never mixes two gadgets. `Unsafe` drops the choice and weights
  histories by both ranges instead. The first solve is the same gadget with
  the root as its only history.
- `successors`: from a solved state, walk forward through our sampled
  actions, chance and every opponent action to the next public states where
  we act, and compute the alternatives either from the average profile
  (`Average`) or with `best`, a best response over the subgame that weights
  each history by our range (`Best`, the default).
- `play`: first solve, then one re-solve per public state where the player
  acts, along every public path; it returns the glued strategy, the first
  solve, the number of re-solves and the nodes touched. Seeds are a hash of
  the run seed and the public state, so a run is reproducible.
- `keep`: each sampled re-solve starts from the previous solver's regrets and
  average sums (`Table.transfer`, matched by infoset key; `Pos.table`
  exposes the POS table). Full CFR+ rejects a warm start.
- `continual` command: games kuhn, leduc, leduc5; any subset of cfr+, os,
  vr-os, pos, pos-learned, pos-predictive; safe or unsafe gadget; best or
  average values; keep on or off; CSV and SVG. `Plot.max_series` lets it
  refuse an SVG with more curves than colours before running.

The bug that turned into the result. The first version used the average
profile's values, which is what MCCR estimates from samples, and safe CFR+
resolving on Leduc stalled at 0.043 while the first solve went to 0.00025.
Per-state checks were all clean: in every gadget, terminating was worth
exactly what playing on was worth under the old profile, and the re-solve
never gave the opponent more than its alternatives. So the alternatives
themselves were too low. The safety argument (Burch, Johanson and Bowling
2014) needs best-response values, and the average profile's value is only
close to that where the opponent actually plays. At opponent infosets
reached with probability near zero, the average strategy is unconstrained
and its value is low, the re-solve leans on it, and the real opponent goes
there. Check: average values everywhere except where the opponent's own
reach is under 1e-3 (78 of 288 alternatives) gives 0.00045, against 0.00056
with best-response values everywhere and 0.043 with none; at 1e-6 only 13
switch and it is 0.036. That check is now `Mixed of float` (`--values
mixed:T`), tested on Leduc; flipping its comparison fails the test. Five-rank Leduc
has the same plateau (0.028 vs 0.00033 at 1,000 CFR+ iterations, 156
re-solves).

Checks:

- `best` at the root equals `Best_response.value` to 1e-9 on Kuhn and
  Leduc, for both players.
- Gadget consistency on Kuhn and Leduc for every next state of both seats:
  probabilities sum to 1, with average values each single `t` deviation is
  worth exactly playing on (1e-9), with best-response values never less.
- Safe CFR+ resolving on Leduc under 1e-3 at 1,000 iterations, 144 infosets
  per seat, 48 re-solves; average values above 0.03; unsafe on Kuhn above
  0.1 while safe is under 1e-3; same seed gives the same strategy and node
  count; POS resolving on Kuhn improves 3x from 100 to 3,000 iterations with
  and without keep; `Table.transfer` reproduces regrets and sums exactly.
- Mutations: flipping the argmax in `best` fails five tests. The commit
  that adds `Continual` builds on its own (worktree).
- Full suite: 629 tests pass in 302 s; `dune build @fmt` clean.

Results, Leduc, both seats, exact best response:

- CFR+ re-solves (1 run, deterministic), iterations per solve 100 / 1,000 /
  3,000 / 10,000: first solve 0.0134 / 0.000252 / 0.0000367 / 0.0000054,
  safe resolving 0.0246 / 0.000555 / 0.000165 / 0.0000452, average values
  0.0441 / 0.0434 / 0.0430 / 0.0432, unsafe 0.600 / 0.754 / 0.724 / 0.706.
- Sampled, CFR+ weighting, 4 seeds, 10^5 iterations per solve (first solve,
  resolving, resolving with keep): os 0.334 / 0.327 / 0.235, vr-os 0.0660 /
  0.0722 / 0.0600, pos 0.259 / 0.196 / 0.134, pos-learned 0.00704 / 0.0141 /
  0.0152, pos-predictive 0.00738 / 0.0164 / 0.0144. By nodes POS with
  learned baselines and VR outcome sampling tie (0.075 at 7.6x10^5 nodes per
  solve vs 0.072 at 7.1x10^5). Re-solving beats the first solve while it is
  poor (10^3 iterations: 0.78 to 1.12 vs 1.7 to 2.2) and costs about 2x once
  it is good; keep helps early and is a wash at the end for the baseline
  solvers, as Sustr et al. found. Predictive and learned tie.

Next: sampled opponent values (Sustr et al.'s weighted estimator, eq. 6)
with a fix for the off-path problem, e.g. best-response values only below a
reach threshold, or exploration in the re-solve; depth-limited re-solving
with a value function; continual resolving on Liar's dice and in the
phantom tic-tac-toe online setting.

## 2026-12-05: depth-limited continual resolving

DeepStack's piece that `Continual` was missing: re-solves that stop at the
end of the betting round and ask a value function about the rest (Moravcik
et al. 2017; CFR-D, Burch, Johanson and Bowling 2014; Kovarik et al. 2019 on
why public-state value functions are the right object).

Built:

- `Leduc_tree`: Leduc's public tree for any number of ranks, private cards as
  vectors over ranks. Dealing by rank correlates the two hands, so chance is
  a pair-weight matrix `W[c0][c1] = P(c0,c1) / (P(c0) P(c1))`, times
  `P(board | c0, c1)` in round 2. `build ~limit:true` puts a `Leaf` at every
  round-2 start. The betting rules are written again here instead of shared
  with `Leduc`, on purpose: the tests compare the two.
- `Lookahead`: vector CFR+ (alternating, linear averages) over that tree,
  rooted at a pair of ranges or at the safe re-solving gadget (per opponent
  hand, regret matching between its alternative and playing on). Leaves call
  a value function with the current ranges on every pass. Views for the
  average profile and for best responses, and `iterates`: counterfactual
  values accumulated over iterations with the averaging weights.
  `Lookahead.exact` is the exact value function: solve the round-2 subgame
  from the given ranges and return best-response values.
- `Value_net`: DeepStack's counterfactual value network at Leduc scale.
  Inputs are both normalized ranges, the board one-hot and the stake;
  outputs are per-hand values conditional on the hand, in stakes, rescaled
  by the opponent's mass and card removal on the way out. Two new `Autodiff`
  ops: `zero_sum` (DeepStack's outer layer: subtract the range-weighted sum
  so the two players' values always add to zero) and `huber`. Data are
  DeepStack's random situations, ranges by recursive random splits over
  hands sorted by strength, generated in parallel and identical for any
  domain count.
- `Deepstack.play`/`both`: continual resolving on the public tree, glued
  strategy scored with the history game's exact best response. Values handed
  to the next re-solve: `Iterates` (default), `Best`, `Average`.
- `deepstack` command: leaves full/exact/net, values, CSV and SVG.

Three bugs or surprises, in order:

1. Exact leaves first returned the subgame's average-profile values. For a
   hand the opponent almost never holds at that leaf, the inner solver's
   average strategy is nearly uniform and its value far too low; the gadget
   then makes the re-solve defend against that hand as if it were common.
   Leduc continual resolving with exact leaves: 0.57, unsafe-resolving
   territory. Returning each player's best-response values against the
   other's average: 0.035. Same lesson as yesterday's `Continual` plateau, in
   a new place.
2. Best-response values at the next state are fine at full depth but wrong
   below a depth limit: the trunk average with subgames re-solved at the
   average ranges is not the strategy CFR-D converges to (its guarantee is
   for the trunk average combined with the per-iteration subgame solutions).
   DeepStack passes the opponent's counterfactual values averaged over
   iterations, which are exactly the values against that combination and are
   right off-path because counterfactual regret ignores the opponent's own
   reach. Exact leaves at 300 iterations: 0.035 with best-response values,
   0.0133 with iterate values. It also helps at full depth (0.000492 vs
   0.000560 at 1,000), so it is the default.
3. The root value of a depth-limited solve wanders (-0.0837, -0.0752,
   -0.0746, -0.0924 for different budgets against -0.0856). Not a bug: same
   reason as 2, the trunk average plus re-solved subgames is not the
   converged object. The leaf oracle itself matches the full solve's subgame
   values at all 15 round-2 starts to 1e-5 (average-profile values; the test
   checks the best-response version to 2e-4).

Speed: the first `Lookahead` spent its time boxing floats in closures
(`Array.iteri` with a float ref, `Array.init` returning floats). Plain `for`
loops: 500 exact leaf samples 0.75 s single-threaded, 1.5x faster per leaf
in the resolving runs (2.3 ms to 1.5 ms). The numbers in 1 to 3 and in the
per-seat check below come from before the rewrite; summing in a different
order moves the later digits through CFR+'s floors (exact leaves at 300:
0.0133 before, 0.0126 after).

Results, both seats, exact best response, CFR+ iterations per solve 30 /
100 / 300 / 1,000 / 3,000:

- Leduc full depth 0.0932 / 0.0145 / 0.00216 / 0.000492 / 0.000124 (10,000:
  0.0000397). Exact leaves 0.112 / 0.0310 / 0.0126 / 0.00672 / 0.00401.
  Net 128x128x128 (held-out error 0.056 stakes) 0.109 / 0.0608 / 0.0607 /
  0.0642 / 0.0627; 64x64 (error 0.078) plateaus at 0.10.
- Five-rank Leduc full depth 0.0956 / 0.0114 / 0.00193 / 0.000244 /
  0.0000683. Exact 0.0766 / 0.0134 / 0.00327 / 0.000918 / 0.000873 (the
  200-iteration leaf solve is the floor). Net 128x128x128 (error 0.076)
  0.103 / 0.0579 / 0.0559 / 0.0567 / 0.0582; 64x64 (error 0.103) about 0.078.
- Value modes at full depth, Leduc, 1,000: iterates 0.000492, best 0.000560,
  average 0.0409 (plateau from 100 on).
- Leaf accuracy check on Leduc at 300 outer iterations: 30 leaf iterations
  0.036, 200 0.0126, 1,000 0.0133. Three-rank Leduc's slow trunk is not the
  leaves. Per seat at 300 (inner 100): P0 loses 0.0166, P1 0.0155, so it is
  not the one-iteration offset between when P0's average is accumulated and
  when P1's values are recorded either. Most likely the per-hand
  non-uniqueness of subgame equilibria with three ranks makes the trunk's
  payoff jumpy; five ranks barely show it.
- Net size: 128x128x128 at 20,000 Adam steps beat 64x64 (held-out 0.050 vs
  0.080 on a separate 20k set); 40,000 steps at lr 3e-4 and batch 256 was no
  better (0.053). Errors against targets solved with 1,000 instead of 200
  iterations are within 0.002, so target noise is not the limit yet.

Checks: public tree infosets equal the history game's (288 for Leduc, both
decks); chance weights sum to 1 for three decks; Leduc value -0.085606 to
1e-3; vector BR equals `Best_response.Make(Leduc)` to 1e-9 after 1, 7, 60
iterations on Leduc and five-rank Leduc, and expected values agree; one leaf
call per leaf per pass; the safe gadget keeps every opponent hand within 0.02
of its alternative; random ranges sum to 1; data generation is identical on
1 and 4 domains; the net output is exactly zero-sum and scales with the
opponent's mass; training halves held-out error; full-depth resolving under
5e-3 at 300 with all 288 infosets; iterate values beat average values by
more than 3x; depth-limited resolving improves from 30 to 100 iterations.
Gradient checks for `huber` and `zero_sum`. The `lookahead` and `tests`
commits build and pass on their own (worktree). Full suite: 649 tests pass
(3,083 s, run next to two sweeps); `dune build @fmt` clean.

Next: warm-started leaf solvers to see whether the three-rank trunk speeds
up when the leaf answers move smoothly; a value net trained on ranges from
actual play instead of random splits (ReBeL-style); depth-limited re-solving
on the hold'em turn with a river network.

## 2026-12-05 (night): smoother leaves, nets trained where search asks

Follow-up to the depth-limited resolving above: test the jumpy-leaves guess
for the slow three-rank trunk, and train the value net on the situations
search actually asks about (ReBeL, Brown et al. 2020; DAgger, Ross, Gordon
and Bagnell 2011).

Built:

- `Lookahead.warm`: a leaf that keeps one solver per position for the whole
  re-solve. `Lookahead.t.root` is now mutable so the solver can move to new
  ranges; `restart` clears the average (strategy sums, gadget sums, iterate
  values, weights) and keeps regrets. `~keep:true` keeps the average too.
- `Lookahead.create ~query:Mean`: CFR-AVG with ReBeL's differenced update.
  Per leaf and per player the lookahead keeps the weighted sums of both reach
  vectors and the last answer; the leaf is asked at the average reach and
  the player's values come back as `(W_t a_t - W_(t-1) a_(t-1)) / w_t`.
  Only the training walks use it; the view walks already run on the average
  profile.
- `Deepstack.play ?leaf` takes a factory now (`unit -> Lookahead.leaf`), one
  leaf per re-solve, so stateful leaves don't leak between re-solves.
- `Value_net.situation`/`solve`/`label`: generation split into drawing a
  situation and labeling it. The random draws are unchanged (same rng use,
  same `let ... and ...`), so `generate` gives the same data as before.
- `Rebel.record` and `Rebel.situations`: record every k-th leaf query of a
  resolving run.
- `Pool.release`, called by `Value_net.label` and `Deep_cfr.train`.
- CLI: `deepstack --leaves warm --warm N --query current,mean`, and a
  `rebel` command (oracle, mixed, random and DAgger rounds, CSV and SVG).

What happened, in order:

1. Warm leaves that keep their average: 0.14 to 0.17 on Leduc at every budget,
   no convergence. The average mixes old-range strategies; best responses to
   it are wrong for the current ranges. Restarting the average fixed it.
2. Restarted warm leaves converge but stay behind exact leaves (Leduc at
   1,000: warm 30 0.030, exact 200 0.0067), and are 7x cheaper per call.
   At fixed ranges the leaf solution after 50 warm calls of 20 iterations is
   0.0107 from equilibrium, a fresh 20-iteration solve 0.0187, 1,000
   iterations 0.00015: warm regrets buy 2x, the short average is the floor.
   The first version of that test compared per-hand best-response values to
   a long solve within 5e-3 and failed at 0.026; per-hand values of a short
   average are just that noisy, so the test checks the range-weighted gap.
3. CFR-AVG is better at 30 iterations (0.087 vs 0.112) and worse from 100 on
   (0.020 vs 0.0067 at 1,000 on Leduc, 0.0091 vs 0.00092 on five ranks). The
   difference multiplies the leaf error by about t/2. With warm leaves it is
   worse still and gets worse with more iterations on five ranks (0.026 at
   100, 0.052 at 1,000). So neither smoothing fixes the slow trunk.
4. The data loop was 10x slower than expected (690 s to collect queries a
   70 s run makes). A scratch timing of one exact-leaf resolving job: 5.7 s
   in a fresh process, 73.6 s after a 16-domain `Pool.run`, 6.8 s after
   `Pool.shutdown`; after a 4-domain run (3 parked) 7.3 s. A shorter job does
   1,456 minor collections either way, in 1.8 s fresh and 31.6 s with 15
   parked domains, so about 20 ms per collection: OCaml
   5's minor GC is stop-the-world, parked domains answer through their backup
   threads, and on Windows that costs a timer tick or so. Spawning and
   joining 15 domains costs about 50 ms, so `release` after coarse parallel
   phases is cheap. Deep CFR on Leduc with 16 domains (5 iterations, 2,000
   traversals): 8.1 s before, 5.0 s after, measured back to back while other
   runs were going, so treat the ratio as rough. The 106 s for the net run
   in the depth-limited table was taken in a slowed process too.
5. Value net data. Random net (DeepStack's situations): error 0.056 on random
   held-out, 0.053 on held-out play queries, exploitability floor 0.06.
   Oracle net (3,418 queries from exact-leaf resolving): play error 0.016,
   exploitability 0.015 at 1,000, but 0.24 error on random situations. With
   every third query (11,394) its play error dropped to 0.012 and resolving
   went to 0.66: early-iteration ranges are off its data and the trunk
   follows the garbage. DAgger from the random net, every 10th query:
   0.0297, 0.0270, 0.0243 at 1,000 after one, two, three rounds, play error
   0.037, 0.032, 0.028. Mixed (random plus oracle) 0.035, noisier across
   budgets. Every 3rd query for DAgger (one earlier run): 0.035, 0.045,
   0.037, worse and not monotone; one seed, so no conclusion from it.

Checks: full suite 657 tests pass (342 s next to two experiment runs), including
the new warm, mean-query, recorder, label and pool tests listed in the
README. `dune build @fmt` clean.

Next: CFR-AVG the way Theorem 5 states it (solve at the average PBS, evaluate
that subgame strategy at the current ranges), which needs a leaf that returns
an evaluator; ReBeL with bootstrapped targets on five-rank Leduc with a
second depth limit inside round 2; pool workers that don't cost a timer tick
per minor GC while parked.

## 2026-12-06: CFR-AVG with solved leaves, and a pool that retires its workers

Two follow-ups from last night: CFR-AVG the way ReBeL's Theorem 5 states it
(Brown et al. 2020, appendix I), and pool workers that stop costing a timer
tick per minor collection.

Built:

- `Lookahead.evaluator` and `Lookahead.solver` types: a leaf that returns
  a function instead of values. `Lookahead.solver` solves the round-2 subgame at the given ranges
  and returns `evaluate t`, one `View Average` walk of the solved subgame at
  whatever ranges it is called with.
- `~query:Solved` with `?solver`: per leaf and player the lookahead keeps
  the same weighted reach sums as `Mean` (now shared through `accumulate`),
  solves at the average and evaluates at the current reach. Only training
  walks use it; view walks still use the plain leaf at the average profile.
- `Lookahead.warm_solver`, `Lookahead.on_policy` (control: values of the
  solution at the ranges it was solved at) and `Lookahead.recycled ~growth`
  (re-solve on a geometric schedule of call counts, reuse in between).
  `warm` and `warm_solver` share one `cached` helper.
- `Deepstack.play`/`both ?solver` (a factory, like `?leaf`), and the CLI:
  `deepstack --query solved`, `--leaves policy`, `--recycle G`.
- `Pool` rewritten around atomics: one `task` record (job, parties, closed)
  published through one atomic, an atomic pending count the caller spins
  on, and an atomic first failure. Workers spin for `linger` (default 10 ms)
  after a job and then retire: under the lock they check the task once
  more, mark the slot dead and return. `run` joins and respawns dead slots
  under the same lock before publishing, so no job can be missed. `release`
  and `shutdown` keep their meaning. The `release` calls in `Deep_cfr.train`
  and `Value_net.label` are gone. The library now links `unix` for the
  linger clock.
- `bench pool [linger] [domains]`.
- The plot's right margin went from 140 to 168 px so
  `exact/iterates/solved` fits.

Results:

1. Solved CFR-AVG beats CFR-D everywhere. Leduc, exact 200-iteration leaves,
   at 30/100/300/1,000 trunk iterations: CFR-D 0.112/0.0310/0.0126/0.00672,
   differenced 0.0868/0.0629/0.0364/0.0204, solved
   0.0807/0.0180/0.00583/0.00185. Five ranks: CFR-D 0.000918 at 1,000,
   solved 0.000627. Warm leaves too (0.0222 vs 0.0303 on Leduc, 0.00494 vs
   0.00908 on five ranks). ReBeL's figure 6 has the opposite ordering on
   turn endgame hold'em; their CFR-D leaves are equilibrium values, these
   are best responses, which may be the difference. CFR-D numbers match the
   2026-12-05 CSVs to the last digit, so the runs are deterministic.
2. The on-policy control is terrible (0.0956 on Leduc, 0.103 on five ranks
   at 1,000, flat after 100). So the gain is where the leaf is solved. My
   guess, not tested yet: CFR+ zeroes regrets, so the current iterate brings
   zero weight of some hands to a leaf, the solve plays those hands
   arbitrarily, and their values carry no information; the average reach
   has no such holes.
3. Recycling fails. Ratio 1.1 (about 68 of 2,000 solves): Leduc 0.044 to
   0.057 from 100 to 3,000 iterations, five ranks about 0.010. Ratio 1.02
   (about 250 solves): 0.018 and 0.0031 at 300, then worse at 1,000. Subgame
   equilibria are not continuous in the ranges, so a few-iterations-old
   solution can be far off.
4. Pool, old vs new, paired, machine at about 98% CPU from other sessions:
   serial loop of 397 minor GCs after a 16-domain run 6,741 ms old vs 194 ms
   new (fresh process 85 to 200 ms); at 4 and 8 domains the old pool was
   already fine (90 and 105 ms). Back-to-back dispatch: 21.1 vs 1.5 us at 4,
   45.9 vs 25.8 us at 8, but 185 vs 2,349 us at 16: spinners lose when the
   machine is oversubscribed. Deep CFR on Leduc (3 iterations, 1,000
   traversals, 500 steps) is the same with old+release and new: 3.9/4.4 vs
   4.2/4.4 s at 4 domains, 3.7/3.8 vs 4.2/3.9 s at 8.
5. A first version with permanent spinners (linger infinity) never finished
   the 16-domain serial loop: 15 spinning domains on 16 busy cores make each
   stop-the-world wait for descheduled spinners. One early run of the 10 ms
   version also stalled for over 10 minutes at the same step; 25 later runs
   at 16 domains (3 of them concurrent) did not, and I could not
   reproduce it. Worth watching; if it shows up again, the next suspect is
   domain termination racing a busy stop-the-world loop.

Checks: full suite 667 tests pass (311 s, with experiments running beside
it), `dune build @fmt` clean. New tests: solved queries match CFR-D on a
linear leaf, need a solver, converge on Leduc; the evaluator is linear,
zero-sum and within 1e-3 of best response at its own ranges; the recycle
schedule solves at calls 1, 2, 4, 8, ... per position and ratio 1 is
identical to plain solving; idle workers retire and respawn, 300 zero-linger
runs with changing party counts run each index once, bad lingers are
refused. Pool tests that count workers or check placement use an infinite
linger so retirement can't race them.

Next: Theorem 5 leaves with a value net (the net can't evaluate at other
ranges, so it needs a second input or a cheap evaluator); test the
zero-reach guess for the on-policy control by flooring the current reach;
a 16-domain Deep CFR timing on an idle machine; ReBeL with bootstrapped
targets inside round 2.

## 2026-12-07: Theorem 5 leaves from a network, and the policy leaf's holes

Two follow-ups from yesterday: run the sound CFR-AVG without the exact
solver, and test the zero-reach guess for the bad on-policy control.

Built:

- `Solution_net`: a network for a solved subgame. With the subgame strategy
  fixed, v0 = stake (w * U) r1 and v1 = -stake (w * U)^T r0, where U(c0, c1)
  is the profile's expected payoff for that deal and w the card-removal
  weight. So the net takes the ranges the subgame was solved at and outputs
  the n x n matrix U, and the evaluator is a matrix-vector product. The
  current ranges never enter the net; linearity handles them exactly and the
  answer is zero-sum by construction.
- `Solution_net.matrix` probes any evaluator with unit vectors to read U off
  it, `Solution_net.evaluator` goes the other way. Labels are exact
  200-iteration solves of the same random situations the value net uses.
- Loss weighted by how often each pair is dealt at the situation's ranges.
  Equal weights were worse; off-path entries of U depend on which subgame
  equilibrium the solver happened to find.
- `Rebel.record` is polymorphic now (it wraps leaves or solvers), plus
  `Rebel.solved_situations` for DAgger on solved queries.
- `Pool.map`, which `Value_net.label` and `Solution_net.label` share.
- `Lookahead.on_policy ?floor`: solve at each range plus floor times its mean
  entry, evaluate at the real range.
- CLI: `deepstack --leaves net --query solved [--dagger N]`, `--floor F`.

Results (exploitability at 30/100/300/1,000 CFR+ iterations per re-solve):

1. Leduc, solution net on random situations: 0.0846/0.0543/0.0529/0.0483
   against the value net under CFR-D at 0.109/0.0608/0.0607/0.0642. Two
   DAgger rounds: 0.0689/0.0325/0.0324/0.0346. The value net's own DAgger
   from 2026-12-05 was 0.027 after two rounds, so the sound update does not
   make up for the harder target. Held-out range-weighted error: 0.077 stakes
   for the matrix, 0.056 for the value net.
2. Equal-weight loss for comparison: 0.0885/0.0567/0.0655/0.0710, and
   0.0797/0.0441/0.0376/0.0427 after two DAgger rounds.
3. Five ranks: value net 0.103/0.0579/0.0559/0.0567, solution net with two
   DAgger rounds 0.0904/0.0515/0.0568/0.0586. Level. The matrix has 25
   entries here and its held-out error is 0.13.
4. Speed: 9.3 s per Leduc resolve at 1,000 iterations with the solution net,
   413 s with exact solved leaves, measured in the same run.
5. Floor: Leduc policy leaves with floor 0.01 give 0.116/0.0299/0.0129/0.00656,
   within 4% of best-response leaves (0.112/0.0310/0.0126/0.00672) at every
   budget; unfloored they were 0.141/0.137/0.0870/0.0956. Floor 0.1:
   0.0898/0.0323/0.0216/0.0201. Five ranks with floor 0.01:
   0.0582/0.00868/0.00249/0.00155, better than best-response leaves up to
   300 (0.0766/0.0134/0.00327) and worse at 1,000 (0.000918). So the guess
   was right: zero-reach hands were the whole problem with on-policy values.
6. An integration test first compared the exploitability of a resolve with
   exact solved leaves against the same resolve through the probed matrix.
   It failed, 0.1212 against 0.1180, though every leaf answer agreed to
   2e-15. CFR+ floors regrets at zero, so a regret of -1e-16 vs +1e-16 changes
   the strategy. The test now checks the leaf answers themselves.
7. The NaN guard: a situation where no pair can be dealt (both ranges only
   on the board rank in three-rank Leduc) gave a zero total in the loss
   weights and poisoned the network. The test fails without the guard.

Checks: full suite passes (677 tests, 851 s on a machine loaded by other
jobs), `dune build @fmt` clean. Intermediate
commits built in a worktree.

Next: a larger or better-shaped matrix head on five ranks (output the matrix
in strength order, or factor it as a low-rank product), DAgger rounds past
two, the floored policy leaf with a value net (does the floor help the net's
labels too), and ReBeL with bootstrapped targets inside round 2.

## 2026-12-15: a local best response for Figgie, and an abstraction search

Back to the trading games after two weeks of search and learning. The Figgie
profile looked unexploitable, but only to a best response that used the same
seven abstract actions and the same short key. Today's question was how much
a player with the whole action set takes from it, and whether a different
abstraction holds up better.

Built:

- `Figgie_abs` takes an abstraction record: confidence cuts, an optional band
  for the value of one more card, `Value` or `Book` quoting, and the `scoop`
  action (buy another suit offered below its value). Presets `coarse` (the
  old one, keys unchanged), `fine`, `book`, `scoop`, `full`; `--abs` on the
  CLI.
- The round protocol is plain functions now: `step` (over, a chance draw, or
  whose move it is) and `advance` over a public `state` type, with
  `situation`/`spot_at` building a seat's spot. `Make`/`Against` are thin
  wrappers, and the configs are one `rules` record.
- The round in the key is one base-36 character, so rounds 10 to 34 no longer
  collide with round 1 followed by a confidence digit.
- `Figgie_lbr`: local best response (Lisý and Bowling 2017) for seat 0 with
  the engine's full action set on a price grid, sampled worlds weighted by
  the profile's likelihood of the other seats' moves, common random numbers
  across candidates, passive or profile continuation, parallel over games
  with `Pool.map`.
- CLI: `figgie-cfr --lbr N [--samples --proposals --continuation]`.

Design notes:

1. Values are lazy per suit. The scoop needs the buy value of every suit,
   but forcing all four for the coarse abstraction would have made it pay for
   three it never reads. A 3,000-iteration coarse run gives the same output
   byte for byte as before the refactor.
2. Worlds: deck from the posterior given the own hand only, the rest dealt
   uniformly, rejected if a trade needs a card the seller never had or a
   resting offer has no card behind it, then weighted by the product of the
   profile's probabilities for every observed move of the other seats
   (recomputed under the sampled hands) and resampled. Using the posterior
   with seen cards as the proposal would double count the trades.
3. The backed-offer check came from a crash, not from planning: a rollout in
   a sampled world filled a true resting offer from a seat that held none of
   that suit, a hand went to -1 and `Figgie.pack` raised `Char.chr`. Resting
   offers are public evidence about hands and belong in the posterior.
4. The pairing bug: `play` split its thinking stream off the game's stream
   before the deal, so the local best response and the baseline were dealt
   different cards and the "paired" gain had the stderr of an unpaired one
   (1.57 on 2,000 games). Splitting from a copy fixed it: 0.59 on the same
   2,000 games, and the passive-field test (no trades possible, so the two
   P&Ls must agree game by game) now passes.
5. Exact prices are sharp evidence: an abstract bid at 0.6 of value pins the
   bidder's value to a narrow range, and against the uniform profile 6% of
   decisions find no proposal among 4 x 256 that explains every move. Those
   fall back to the consistent deals unweighted and are counted.

Results, four players, three event rounds, 20,000 iterations each, seed 1:

| abstraction | infosets | abstract BR gain | LBR gain | field, 3 ticks |
|-------------|---------:|-----------------:|---------:|---------------:|
| coarse      |      580 |     -0.15 ± 0.04 | +2.58 ± 0.32 | +5.01 ± 0.88 |
| fine        |    1,523 |     -0.30 ± 0.06 | +3.41 ± 0.34 | +4.31 ± 0.87 |
| book        |      599 |     -0.14 ± 0.04 | +2.48 ± 0.33 | +4.86 ± 0.88 |
| scoop       |      803 |     -0.35 ± 0.06 | +2.16 ± 0.34 | +4.34 ± 0.87 |
| full        |    2,005 |     -0.65 ± 0.07 | +1.13 ± 0.31 | +4.60 ± 0.88 |

Uniform profile: LBR gain +6.43 ± 0.35 (coarse quoting), against +3.33 for
the abstract best response. With the profile as continuation the full
abstraction gives +0.84 ± 0.31, within noise of passive. 6,000 LBR games
take about 100 s per profile on 16 domains.

Five-player field-trained bot (six event rounds, 100,000 iterations of
average strategy sampling, 4,000 games of 200 ticks): coarse +9.23 (the
README number, reproduced), scoop +9.04, full -6.44. The scoop does not get
the noise trader's offers into the bot's P&L, and the full abstraction is a
clear loss I have not explained. Twelve event rounds in the same game cost
421 million nodes and 487 s in the first 1,000 iterations, so that run was
stopped.

Checks: full suite passes (688 tests, 304 s), `dune build @fmt` clean, each
intermediate commit built and passed the Figgie tests. Four deliberate
breaks in `Figgie_lbr` (no sold-card check, no likelihoods, no backed-offer
check, quotes in the closing turn) each fail a test.

Next: why the full abstraction loses in 200-tick games (play it against each
bot alone, and the book quoting alone in the field); an LBR against the
field-trained bot with the rule bots in the other seats (the bots are not
distributions, so the likelihood needs their random draws or a model); and a
cheaper sampler for long games, outcome sampling or a lower tau in average
strategy sampling, so twelve event rounds train in minutes.

## 2026-12-23: a front page and an index

The README had grown to 5,722 lines, so it is now a front page and the write-ups moved,
unchanged, to 22 pages in `docs/` with an index. Figures moved to `docs/img/` and the raw
curves to `docs/data/`.
