# Testing

The tests check against numbers that come from outside this code:

- OpenSpiel's published values: NashConv of the uniform policy is 11/12, of
  always-pass is 2, and of every member of the equilibrium family is 0. The
  best-response actions against uniform match theirs, including an exact tie
  (a king is worth 1.5 either way). After two CFR iterations the average
  strategy at `Qb` is exactly [1/4, 3/4].
- A property test (qcheck, 300 random profiles): the best response equals the
  maximum over all 64 pure strategies, enumerated by brute force, and playing
  it earns exactly that value.
- Payoffs and game values derived by hand, including -1/18 for the
  equilibrium family at several values of alpha.
- Regret matching on rock-paper-scissors converges to uniform in self-play.
- Leduc: OpenSpiel's NashConv of 4.747222 for the uniform policy and 2 for
  always taking the first action, hand-counted tree sizes, and payoffs worked
  out by hand (raise-fold, re-raise-fold, a pair beating a king, a split pot,
  the 13-chip maximum pot).
- Liar's dice: OpenSpiel's 24,576 infosets, tree sizes counted in closed form
  for four variants (1 + m^2 (2^(B+1) - 1) histories with m rolls per player
  and B possible bids), roll
  probabilities, bid truth with and without wilds, and game values from an
  independent sequence-form LP, including -7/258 for the standard game.
- Goofspiel: OpenSpiel's 2,124 and 3,608 infosets, terminal counts and
  closed-form infoset counts for the open game, payoffs and infoset keys worked
  out by hand, and from Rhoads and Bartholdi (2012) the 12.52 example, all 25
  entries of their 5-card first-move table and the exact 510-digit fraction of
  its first entry. The exact and float recursions agree on every 4-card
  subgame, and the recursion's profile has NashConv 0 in the game tree.
- Phantom tic-tac-toe: on four small boards the belief-search counts of
  information sets and infoset-action pairs equal those of the generic tree
  builder, and the history and terminal counts equal the generic tree walk
  (which also checks perfect recall). The phantom best response equals the
  generic one to 1e-9 for uniform and DCFR profiles, parallel equals serial,
  and the 3x3 abstract sizes are pinned to counts from a second, separately
  written belief search. The baseline-corrected outcome sampler stays
  unbiased (the mean of 100,000 frozen root estimates sits within four
  standard errors of the exact value of the current strategy, with and
  without baselines), history baselines cut the estimator's variance more
  than 100x on abrupt 2x3, and on 2x3-2, where every history has one value,
  the estimate has zero variance. Frozen estimates leave training untouched.
  Predictive baselines pass the same unbiasedness and zero-variance checks.
  The history table counts one lookup per node touched, never more evictions
  than misses, and a 2^4-slot table evicts at least ten times as often as a
  2^20 one. On 2x3-3 with regret matching+ the eager average beats the late
  one by 3x and predictive beats late.
- Local best response: never above the exact best response for 200 random
  Kuhn profiles and 20 each in Leduc and Goofspiel under three rollouts, equal
  to it for Kuhn's second player (who never moves twice), equal to it with the
  best response as the rollout, no gain at the Kuhn equilibria, and Kuhn
  choices against a uniform opponent worked out by hand.
- Auctions: payoffs and best-response gains against an explicit game tree
  built separately (24 rule, tie and reserve combinations, random profiles),
  the fast solver matching the full-tree n-player CFR iterate for iterate,
  Rasooly and Gavidia-Calderon's Propositions 2 and 3 by exhaustive search in
  rationals, truthful bidding as an exact second-price equilibrium, E[min of
  two values] as exact revenue, 1/3 and Myerson's 5/12 from the continuous
  formula, which is itself checked against a Simpson integral, and the
  3 sqrt(2) - 4 mix to 1e-9.
- Lemke: -1/18 on Kuhn and 0 on two-rank Leduc through the zero-sum adapter,
  the unique mixed equilibrium of a 2x2 game with no pure one (2/3 and 1/4),
  priors that steer Battle of the Sexes to either pure equilibrium, the x = 10
  split-tie mix in nineteenths, zero NashConv from the independent auction
  evaluator for void and split ties, and a property test over 60 random
  general-sum trees (chance, hidden moves, 2 or 3 actions, depth 2 to 5) that
  every solution is a valid pair of plans with both gains exactly 0. Flipping
  the sign of the child-infoset duals fails three of these.
- Bidding: the same equilibrium as `Auction` on symmetric values, truthful
  bidding as an exact second-price equilibrium with asymmetric priors, 2s
  (and not the naive bid) in the wallet game, and log-supermodularity of the
  affiliated prior at every pair of points.
- Market game: terminal and infoset counts in closed form, payoffs and infoset
  keys along hand-picked paths, the revealing maker's 2/3 loss derived by
  hand, a wide enough market worth exactly 0, and the exact LP value inside
  the DCFR best-response bracket with an exact gap of 0.
- Three or more players: the n-player solver run on two-player Kuhn and
  Leduc (built both natively and through `Multi.Of_game`) reproduces the
  two-player solver's strategies to 1e-11 under all four variants; three-player
  Kuhn's sizes (600 histories, 48 infosets) and three-player Leduc's (396,120
  and 13,878 with suits told apart) match Lu, Zhu and Zhao's table; payoffs
  are worked out by hand, including a split pot and a folded player skipped
  in the second round; the best response equals a brute-force search over all
  16 pure strategies per card (qcheck, 40 random profiles); and DCFR lands in
  the Szafron et al. equilibrium family (second player at -1/48, beta in
  [0, 1], no opening bets) in 2,000 iterations.
- Team play: TMECor values from Farina et al.'s Table 2 for four and twelve
  ranks at every adversary seat, -1/24 as a fraction for the last seat and 0
  for every seat on three ranks; the adversary's exact best response to the
  final distribution (a backward pass over its sequences, not the LP) equals
  the LP value as a fraction; the pricing oracle against brute force over all
  729,000 joint plans of the three-rank game; every column against the tree's
  own value of the pure profile; and the team beats DCFR's Nash family by
  more than 0.004 at every seat.
- Team play without the device: the two-member guessing game where the team
  wins when both pick the same bit and the adversary guesses the other one has
  TME 1/4 and TMECor 1/2 in closed form, and the solver returns 1/4 exactly
  with a root bound of 1/2; on four-rank Kuhn the gap closes to 1e-6, the
  upper bound sits below TMECor and the root bound above it, -1/24 and 7/192
  come out as fractions, the certificate plans satisfy the treeplex equations
  exactly and their exact guarantee equals the reported value, 25 random
  independent pairs never beat the upper bound, the TME beats the guarantee of
  DCFR's Nash strategies, and three ranks gives 0 at every seat. A truncated
  middle-seat run keeps its upper bound above the best certified pair found
  so far, and strong branching with 2 and 8 candidates lands within 1e-6 of
  7/192 with a certificate that `Team.guard` confirms.
- Perturbed LP bound: on Beale's cycling example and on 200 random degenerate
  LPs with duplicated equality rows, `Lp.bound_float` matches the exact
  rational optimum to 1e-7.
- Float LP with warm starts: `Flp` against the exact rational simplex on 400
  random LPs with mixed row types (including infeasible ones), on 200 LPs
  with duplicated equality rows and on Beale's example; adding one to four
  random rows to a solved tableau (after a freeze and thaw) gives the same
  value or the same infeasibility as solving everything in exact rationals,
  on 400 random cases; a chain of six cuts, each warm-started from the last;
  and a dual simplex stopped at zero pivots still reports a valid bound.
- External sampling for n players: on two-player Kuhn and Leduc it matches
  `Mccfr` exactly (nodes touched and every probability) under three
  weightings and both sampled averaging rules; with frozen regrets and two
  alternating profiles on three-player Kuhn, `Weighted` averaging comes within
  0.025 of the exact own-reach mix after 40,000 rounds, `Full` within 1e-12,
  and `Simple` stays more than 0.03 away; a pass only moves the traverser's
  strategy; runs are reproducible by seed; and every averaging rule lands near
  the Szafron family (second player within 0.01 of -1/48).
- The array best response against the old one (kept in
  `test/multi_br_ref.ml`) on random profiles with zeros in them, on three- and
  four-player Kuhn, Leduc and six-card three-player Leduc: values and gains to
  1e-12, and the strategy it returns earns what it claims.
- `Multi_profile`: the distance is zero to itself, symmetric and inside
  (0, 1) for different profiles; mixing two profiles that differ for one
  player gives exactly the mean of their values; mixing a profile with itself
  gives it back.
- Every CFR variant against a slow reference implementation in
  `test/reference_cfr.ml`, written separately: it enumerates histories with
  their reach probabilities instead of carrying them in one walk, evaluates
  every child with its own expected-value pass, and restates the DCFR weights
  from the paper. After 30 iterations on Kuhn the average strategies agree to
  1e-10, for the four named variants and for 20 random (alpha, beta, gamma).
- CFR+ meets OpenSpiel's own CFR+ test (value within 1e-3 and exploitability
  under 1e-3 after 200 Kuhn iterations), and gets Leduc's value to 1e-4 in 500.

- Monte Carlo CFR against exact expectations: from a solver state after a few
  iterations, the test splits off thousands of copies, runs one sampled
  traversal on each, and compares the mean change of every regret and
  strategy-sum entry with the exact expected change computed by a separate
  full-tree walk, within five standard errors. That runs for both samplers,
  both players, on Kuhn and on Leduc, with and without history baselines.
  For entries that are rarely sampled the standard error gets a floor from
  Var X <= max|X| E|X|. The same check must find a slot off by more than five
  standard errors when the baselines are updated eagerly, for both samplers
  on Leduc.
- Public outcome sampling gets the same exact-increment check (both players
  at once, since a pass updates both) for plain, learned and predictive
  baselines, with uniform and on-policy public sampling, and predictive
  baselines in both generic samplers pass it on Leduc. Theorem 3 of Davis et
  al. is checked directly: once every public state has been sampled, or after
  one full-width sweep, the root estimate equals a separate evaluator's exact
  value of the current strategy within 1e-9 on every iteration, on Kuhn,
  Leduc (with plain regret matching, CFR+ and DCFR) and four-sided Liar's
  dice, while learned baselines miss by over 1e-3. A sweep's regrets match
  vanilla CFR's to 1e-12, every history of the tree lands in exactly one
  public state, and a public key that leaks a private card is rejected.
- Continual resolving: the subgame best-response values equal
  `Best_response.value` at the root to 1e-9 on Kuhn and Leduc; in every
  gadget built from a solve, taking an average-profile alternative is worth
  exactly what playing on is worth (1e-9), and a best-response or mixed
  alternative is never worth less. Safe CFR+ resolving on Leduc stays under
  1e-3 with all 144 infosets per seat filled, average values stay above 0.03
  and mixed ones (best response below reach 1e-3) go back under 1e-3, unsafe
  resolving on Kuhn is above 0.1 while the safe one is under 1e-3, and a
  mutation that flips the best-response argmax fails five tests.
- An exact identity: weighted by the current strategy, one traversal's regret
  changes sum to zero at every infoset (qcheck, 200 random states per sampler,
  and for outcome sampling with eager and late baselines).
- External sampling gets Kuhn under 0.01 exploitability in 20,000 iterations
  (mean of five seeds) and Leduc under 0.06 in 100,000, with the game values
  close to -1/18 and -0.0856.
- The random generator reproduces the published SplitMix64 outputs for seed
  1234567, which a separate Python implementation also gives.
- Discounting is weighting: after T iterations discounted with linear factors,
  regrets and strategy sums equal sum t x_t / (T + 1) of the raw increments,
  and DCFR's strategy sums equal sum t^2 x_t / (T + 1)^2 (qcheck, 200 random
  sequences).
- Parallel MCCFR on one domain is bit for bit the serial solver in both modes,
  with and without weighting. Three private rounds on three domains match a
  merge written out by hand. Private runs are deterministic, iteration and
  round counts are exact when the batch doesn't divide the work, and both modes
  converge on 4 domains. A barrier test runs 4 domains through 500 phases and
  checks that none gets ahead.
- The domain pool runs every index exactly once over changing domain counts,
  keeps each index on the same domain across 50 calls, survives 2,000 rounds,
  passes exceptions from workers and the caller back to the caller, and joins
  its domains on shutdown.
- Abstraction: the exact abstraction maps every infoset to itself; solving a
  renamed copy of Leduc with CFR+ and lifting it back gives the full-game
  result exactly; for 40 random abstractions (perfect and imperfect recall)
  and random abstract strategies, the abstract game's value equals the full
  game's value of the lifted strategy to 1e-12; an abstraction that refines
  instead of coarsening is rejected.
- Leduc decks: tree sizes for 13 ranks match the closed forms (6n + 30n^2
  infosets), the contract walk passes for 13x2 and 4x3 decks, and both players
  pairing the board splits the pot.
- Hand strength: values worked out by hand for standard Leduc (E[HS] of 0.3,
  0.5 and 0.7), a mean of exactly 1/2 for 100 random decks, and 2 E[HS] - 1
  equal to the game's own expected payoff when both players check to the
  showdown.
- Clustering: optimal 1D k-means matches brute force over every labeling
  (qcheck, 300 cases); EMD between equal-size samples on a grid equals the
  mean distance between their sorted values; the weighted median minimizes
  weighted L1; k-medians recovers three separated blobs and ends at a fixed
  point where every histogram's nearest center is its own. EMD between sorted
  samples equals the best of all assignments (brute force over permutations)
  and equals the binned EMD on grid samples; quantile k-medians recovers
  three shifted groups, orders buckets by mean and ends at a fixed point.
- Turn features: each hand's river distribution against brute-force hand
  strength on every river, equal distributions always getting equal E[HS^2]
  and equal buckets under every feature, exact EMD with k at least the number
  of distributions giving one bucket per distribution, EMD buckets having a
  lower EMD clustering cost than E[HS^2] buckets, and river buckets staying
  on hand strength whatever the turn feature. Bucketed solves with EMD and
  potential-aware turn buckets match `Cfr.Make` on the bucketed game.
- Re-solving: river roots carry the reach mass `Subgame.lines` reports and
  the pot of their line, restricting a profile to a river and grafting it
  back is the identity, per-hand CBVs sum to the best response, a gadget with
  very low alternatives reproduces the plain solve bit for bit, after 2,000
  iterations of the gadget no opponent hand's best-response value is above
  its alternative (checked on 8 river solves, the worst gap is exactly 0),
  and all four gadgets lower the exploitability of 1-, 10- and
  100-iteration blueprints. After every river is re-solved with any of the
  four, no opponent hand's best-response value at the turn root is higher
  than against the blueprint, including when the blueprint folds its best
  hands so they never reach a river. Max-margin's smallest margin is never
  below resolve's. Gifts are checked against a separate computation: the
  call line's fold value and river-by-river best-response values summed with
  the 1/44 chance weight, and the raised alternatives on the 48 rivers below
  sum back to exactly the gift.
- The hand evaluator: all five-card hands, the best-of-21 property, and hands
  that trip up evaluators (wheels, a third pair as kicker, two sets of trips,
  a flush and a straight in the same seven cards).
- Subgames against the scalar solver: `Flat_subgame` writes the same
  river or turn as an ordinary `Game.S`, with chance dealing every compatible
  pair of hands (weighted by the ranges) and then the river card, so
  `Cfr.Make`, `Best_response.Make` and `Eval.Make` run on it unchanged. On a
  river with overlapping ranges, ties and uneven weights, 25 iterations of
  vanilla CFR, CFR+ and DCFR give the same average strategy as the vector
  solver to 1e-9 at every infoset, and the game value and both best responses
  agree to 1e-9. On a turn they agree for 3 iterations. After that the two
  solvers break an exact tie differently: at one infoset all regrets are zero
  in exact arithmetic, the scalar solver plays uniform and the vector solver,
  with a rounding-size positive regret, a pure fold (most likely
  inclusion-exclusion rounding where every opponent hand reaching the node
  shares a card with mine). Both are valid CFR+ iterates, and the values and
  best responses still agree to 1e-9.
- Exact rivers: the sequence-form LP of a small river is an exact equilibrium
  (each side's exact best response to the other's plan equals the value), its
  strategy mapped onto the public tree has the LP value and exploitability 0
  to 1e-12 there, both best responses of a DCFR average agree between the
  exact sequence form and the vector evaluator to 1e-12, and the DCFR value
  sits within twice its exploitability of the exact one.
- The browser protocol: a sampled session matches a direct `Mccfr.Make` run
  with the same seed (nodes touched, exploitability and every regret), the
  river run's exploitability equals a direct `Subgame` run's at iteration
  100, the hand grid has 169 classes whose combo counts follow card removal
  (3 for QQ and 7 for QJo on Qs Jh 8d 5c 2s), and `web/smoke.js` runs the
  compiled worker in Node through all of it.
- Suit isomorphism: the 24 suit permutations, the symmetry group and number of
  river classes for rainbow, two-tone, paired and monotone boards, and which
  ranges keep the symmetry. Folded and unfolded solves agree to 1e-9 at every
  real infoset on a monotone turn (CFR, CFR+, DCFR) and on a monotone flop
  with two nested chance levels, and the folded strategy is bit for bit equal
  across symmetric hands.
- Hand strength against brute-force enumeration on three rivers, a mean of
  exactly 1/2 over all 1,081 hands, 1 for the nuts and 1/2 for everyone when
  the board plays, and E[HS^2] against the mean of brute-force HS^2 over the
  river cards.
- Bucketed subgames against `Cfr.Make` on the same abstracted game (above),
  float32 runs against double runs, and pruned runs bit for bit equal to
  unpruned ones.
- Regret-based pruning: on a one-bet river where every pruned action leads
  only to opponent decisions, the best response in the catch-up has nothing to
  choose, so RBP has to reproduce plain CFR. After 400 iterations of CFR and of
  linear CFR, with 294 subtrees pruned and 60 windows caught up, the average
  strategies and best responses match to 1e-9 and every cumulative regret to
  1e-6. On a no-limit river with raises (where the best response does choose)
  exploitability after 2,000 iterations is within a third of the plain run's,
  folded and unfolded monotone turns agree to 1e-9 with pruning on, and
  reading the averages in the middle of a run (which flushes the deferred
  strategy sums) leaves the regrets bit for bit unchanged.
- The clairvoyance game from The Mathematics of Poker, on real cards: player 0
  holds the nuts or air with equal weight, player 1 a bluff catcher, and the
  only bet is the pot. Theory says bluff with air half the time, call half the
  time, and player 0 makes 1 chip a hand in a pot of 4 that both players put 2
  into. CFR+ gets the value within 1e-3 and both frequencies within 0.02.
- Bet trees: the fixed-limit river has 10 decisions and 17 terminals with
  payoffs worked out by hand, the turn 100 decisions, pot-fraction raises,
  clamps to all-in and caps land on the amounts computed by hand.
- Ranges: combo counts for every notation (6 per pair, 4 suited, 12 offsuit,
  1,081 random hands on a river), board removal and weights.
- Translation: the pseudo-harmonic identity above, the endpoints and
  monotonicity of all three mappings, translating a tree into itself gives
  the same strategy, adding a size that the translated player never uses
  keeps the game value to 1e-9 and can only raise the best responses, the
  value is linear in the mapping probability, and with a short stack where
  re-raises clamp to all-in every translated node still sums to 1.

Hand-made bugs get caught: a best response that decides from a single history,
a CFR without the strategy cache, an average weighted by t + 1 instead of t, a
discount applied with the previous iteration's t, and CFR+ with simultaneous
updates each fail at least two tests. So do five MCCFR bugs: dropping the
(1 - sigma) factor in outcome sampling, dropping its importance weight in the
strategy sum, weighting by the current strategy instead of the sampling
policy, sampling the opponent uniformly in external sampling, and adding the
square root of the opponent's strategy to its strategy sum. So do six
parallel ones: merging without subtracting the master, an off-by-one in how
iterations are split between domains, giving shared mode a private master,
skipping the copy back after a merge, dropping the per-round discount, and
folding the shared strategy sums without resetting them. The newer code gets
the same treatment: a pool that lets every worker run, a lift that drops part
of the abstract strategy, ties counted as wins in hand strength, round 2
buckets indexed with card and board swapped, k-medians assigning to the
farthest center, an off-by-one in the k-means split points and a weighted
median taken at a third of the weight. For the subgames: dropping the
identical-combo term from folds, counting ties as wins in the showdown sweep,
and the wrong probability for the river card fail 4, 5 and 3 tests, and
translating by a plain average of strategies instead of the reach-weighted
mixture fails the linearity test. Folding with the permutation
instead of its inverse, skipping the images in the best response, composing
nested suit permutations in the wrong order (only the flop test catches that
one), not tying symmetric regrets, unweighted bucket regrets, a float32 path
without the regret floor, and a pruned walk that forgets the strategy sums
each fail at least one test. For regret-based pruning, a catch-up that skips
the pruned action's own regret, no bound at all, a bound that is too tight,
linear CFR without the scale, deferred strategy sums that are dropped or never
flushed, and a mean instead of a best response in the catch-up each fail at
least two tests. Two mutants survive: a bound that leaves out tied hands (too
tight, but it never changed a decision in the tests) and leaving out one
symmetrization after a catch-up, which only matters at rounding level.

For re-solving, a gadget that always plays and alternatives taken from the
blueprint's mean values instead of best-response values each fail at least
one test. The second one still passes the end-to-end safety test, which is
why the per-hand bound test exists. Gifts given whole to every river (times
44) fail the test that sums each river's raised alternatives back up to the
gift on the turn, and a gadget that only covers hands the blueprint brings to
the river fails the test that makes the blueprint fold its sets: their
counterfactual value at the turn root goes up by 26%. Plain regret matching
instead of RM+ in the max-margin chooser fails three tests on convergence.
Gifts from every action instead of only folds survive, and should: they are
still safe, only no longer a lower bound once the other rivers are re-solved.

The predictive variants are checked against a second implementation in the
tests that follows the papers' formulas literally (undiscounted R, the
prediction computed from it each time) on Kuhn, for the named settings and 20
random (alpha, gamma), to 1e-10, and the subgame solver against `Cfr.Make` on
river, turn, bucketed and suit-folded trees to 1e-9. Skipping the swap that
makes the last pass's regrets the prediction, matching without the
prediction, writing R instead of R + r back into the subgame store, and
reading r back without subtracting the old one each fail at least four
tests. For dilated FTRL, leaving the child infosets' values out of the
softmax fails five of its six tests and turning optimism off fails two.

Figgie: the posterior is checked against 198/204 by hand and against the
frequency of the goal suit in 40,000 simulated deals, grouped by the number of
spades held; the expected payout against 50,000 simulated deals of the other
hands; and the average expected payout of a random hand against the ante it
must equal ($50 with four players, $40 with five). Property tests play 40
random games and check that cards and cash are conserved and profits sum to
zero, and that card counting never claims more cards than the deck has.
Splitting tied bonuses three ways instead of two, or counting every sale as a
new card, each fail a test.

The hash-table sampler is checked against the tree sampler on three-player Kuhn
and Leduc (exact equality of nodes touched, average and current strategies,
under three weightings), against -1/18 on two-player Kuhn, against the exact
best response when every seat but one is fixed, and its playouts against exact
expected values. For abstracted Figgie, 400 random games check that the key
alone fixes the action set and that payoffs sum to zero, 40 bot games check
that card counting never rules out the true deck, and a short training run
has to beat the uniform profile by four standard errors on paired deals.
Leaving the junk flag out of the key fails three of those tests.
The same key and payoff checks run for every abstraction, a 14-round game
checks that rounds past nine get their own key, and the book prices and the
scoop are checked by hand on a fixed hand.

The local best response: every candidate move is accepted by the engine on
300 random tables (and quotes rest instead of trading), proposed deals keep
the player's own hand and match the deck card for card, and their deck
frequencies match the posterior within four standard errors over 6,000 draws.
The deal weights are checked on hand-built histories, results are identical
on one and three domains, a field that only passes leaves nothing to win,
and against the uniform profile it has to gain more than three standard
errors. Dropping the sold-card check, the move likelihoods or the
backed-offer check, or allowing quotes in the closing turn, each fails a test.

Opponent exploitation: the value of the restricted game from CFR+ is checked
against the exact sequence-form LP of the same game for four (model, p) pairs
in Kuhn, and the data-biased response with a constant confidence c against the
LP of the restricted Nash response with p = c (equal in Kuhn, where the second
player moves once per hand). A Pareto test checks that each solution beats the
equilibrium, the best response and the solutions for every other p on its own
objective, and that loss and gain both grow with p. At p = 0 the result is a
Nash equilibrium, at p = 1 a best response to the model. The expected budget is
checked to stay at or above 0 against the adaptive opponent on three seeds,
and a plain best response to drop more than 300 below it. Swapping c and 1 - c
in the data-biased coin, or p and 1 - p at the root, fails one and five tests.
PSRO's meta-game solver is checked on rock-paper-scissors, a 2x2 game with a
mixed solution (3/7, 4/7) against (2/7, 5/7) and value 1/7, and a game with a
saddle point, all as exact fractions; double oracle on Kuhn must stop early at
value -1/18 with zero NashConv under both meta-solvers. The warm-started LP is
grown in random row and column orders on 60 random games in exact arithmetic
and must match the cold LP's value exactly, with mixtures checked to be
optimal (every column pays at least the value, every row at most), and on 40
games up to 40x40 in floats to 1e-9. PRD must find the mixed equilibrium of
matching pennies, kill a dominated row and respect its floor. The fixation
probability is checked against the naive formula and against detailed
balance, rho(d) / rho(-d) = e^((m-1) alpha d), and alpha-rank's stationary
distribution against an independent one from squaring the transition matrix
40 times, on a random three-player game and the prisoner's dilemma (which has
to put all its mass on defect, defect for large alpha). The CFR+ oracle must
never beat the exact best response and must come within 1e-3 of it after 2000
iterations against random opponents in Kuhn, Leduc and three-player Kuhn.

The autodiff tape is checked against central finite differences for every
parameter of a two-layer network under both losses, with masked entries and
uneven row weights, and the first Adam step must move every weight by exactly
the learning rate against the sign of its gradient. A 16-unit network has to
fit XOR. The reservoir keeps each of 100 items with probability 0.1 within
0.01 over 20,000 runs. SD-CFR's average is compared to 1e-12 with an
independent one computed on the game itself (string keys, own reach summed
over histories rather than once per infoset) for twelve iterations of Kuhn.
With exact memories Kuhn must get under 0.01 in 200 iterations, and the
network version under 0.04 in 80, for both SD-CFR and the strategy network.

The EFCE gap of a mixture of three random Kuhn profiles is checked against
brute force (every pure plan of the deviator, every pure continuation of every
trigger), and the EFCCE gain of every infoset the same way with the trigger
moved from the sequence to the infoset. The NFCCE gains of a single profile
equal the best-response gains, and an infoset's EFCCE gain never exceeds the
sum of its sequences' EFCE gains. `Coarse` with expected play matches
`Multi_cfr` to 1e-10 in current and average strategy for 200 iterations of
three-player Kuhn with perturbed payoffs (the plain game has exact ties, where
regret matching flips on rounding). Sampled plans must be pure and hit each
action with its probability within 0.015 over 20,000 draws, and CFR-S has to
cut its NFCCE gap by a factor of three between 500 and 20,000 iterations.

The mediated game built from the SW-max plan has to give the LP's values
under obeying and no best-response gain above 1e-9 (Chicken, Sheriff with
one to three items in one round and one item in two rounds), while an
all-swerve plan on Chicken must show a gain of exactly 1 for both players.
At the direct profile `Steer` must report zero off-direct mass and a payment
of 2 alpha. On three-item Sheriff, P = 4 has to reach obeying play, the LP
welfare and a payment of 2 alpha within 2,000 iterations, and unpaid
learners have to stay off-direct with welfare under a third of the optimum.

The scaled-extension chain for Xi has to fill every relevant pair exactly
once (Chicken, Sheriff with one to three items in one round and one or two
items in two rounds). Plans it recommends after random losses must satisfy
every von Stengel-Forges constraint to 1e-12, `Xi.best` has to match the exact
simplex maximizing random integer objectives over the same polytope, and a
learner fed a fixed loss must get its linearly averaged value within 1% of
that maximum in 500 iterations. For `Optimal`, the LP's own plan must have the
LP's welfare and no trigger gain above 1e-9, the lower certificate may never
exceed the upper one, and three-item Sheriff must come out feasible 0.05 below
the optimum and infeasible 0.05 above it. The bisected plan at eps = 1e-4
must have welfare between the optimum minus 2 eps and the exact LP with eps of
incentive slack, satisfy Xi's constraints, and leave no step undecided. Its
mediated game gives an independent check: the `Multi_br` gain against obeying
has to lie between the largest trigger gain and the sum of positive ones, and
the obeying values must add up to the plan's welfare. The direct Lagrangian
with multiplier 1 must stay above the optimum by more than 1, and with 256
must reach it within 1e-3 and gains under 1e-4.

The three concepts get one more check that doesn't go through correlation
plans at all: an LP over distributions on pairs of pure plans, written from
the definitions. Each trigger is a condition on the recommended plan
(reaching the infoset, and for EFCE also recommending the trigger action),
and every pure continuation below the trigger gives one incentive row. On
three-item Sheriff (324 by 8 plans) it must give 420/79, 95/12 and 540/53
like the correlation-plan LP, and on a 3x3 game the correlated equilibrium's
5 and the coarse one's 113/17. The bisection must land inside its eps
bracket for EFCCE and NFCCE as well.

Battleship is checked against OpenSpiel's size table (sequences, infosets and
terminals for six boards), Farina et al.'s 35,241 relevant pairs, placement
masks counted by hand, the rule that only placements leaving room for the
rest of the fleet are offered, a 1x1 game that ends at the first sinking,
zero-sum payoffs at gamma = 1 and the four payoff pairs that can occur with
two ships on a 2x2 board, and the paper's worked example: the exact LP and
the float revised simplex must give (-1/9, -11/18) and the learned plan must
land in its eps bracket. On 2B222 the learned EFCE, EFCCE and NFCCE must be
within 1e-3 of Zhang et al.'s Table 2 and no certified bound may fall below
the published value. Warm and cold bisection must both land in the LP's eps
bracket on three-item Sheriff, with the warm one using fewer iterations; the
exact LP plan must have zero conditional gain, every NFCCE trigger must have
reach 1, and every trigger's gain must be at most the worst conditional gain
times its reach.

The correlation DAG LP is checked against the correlation-plan LP on three
triangle-free games for all three concepts, against the paper's -13/18 and
Sheriff's three fractions, and, where no older LP applies, against the
definitional LP generalized to n players and chance: a three-player
signalling game with a private coin, for each concept and each of four
objectives. The tests also check EFCE <= EFCCE <= NFCCE optima on that game,
-1/18 for player 1 of two-player Kuhn under every concept, information
complexity 12 on three-player Kuhn with four ranks, and that a game with one
infoset spread over two depths is rejected. The Goofspiel LP test now
computes NashConv from the exact sequence-form plans; it used to round-trip
them through float behaviour strategies and only came out exactly zero when
the solver happened to return a vertex with dyadic probabilities.

The blocked matmul is checked against a plain triple loop (values and both
gradients) on 300 random shapes from 1 to 11 in each dimension, with zeros
mixed into both operands so the sparse gather and the leftover columns after
each block of four are exercised.

---

[All write-ups](README.md) · Next: [In the browser](browser.md)
