# Convergence

`cfr-solver compare -g GAME -n N --svg FILE` runs the six algorithms below on
the same budget of work (`--algorithms` picks others) and plots
exploitability of the average strategy. Work is
counted in nodes touched, because an iteration means very different things: a
full-tree pass over Leduc visits 1,939 nodes, an external-sampling iteration
about 45 and an outcome-sampling one about 16. The budget is what N iterations
of an alternating full-tree variant cost (vanilla CFR updates both players in
one pass, so it gets 2N iterations). The chart below is Leduc with
N = 100,000, about 388 million nodes; dashed lines are the sampled methods.

![Exploitability against nodes touched in Leduc hold'em](img/leduc.svg)

| Leduc, nodes | cfr      | cfr+     | lcfr     | dcfr     | es       | os       |
|-------------:|---------:|---------:|---------:|---------:|---------:|---------:|
| 1,000        | -        | -        | -        | -        | 2.92     | 2.59     |
| 100,000      | 3.05e-1  | 1.60e-1  | 2.28e-1  | 1.57e-1  | 5.16e-1  | 1.43     |
| 10^7         | 1.73e-2  | 7.50e-5  | 3.97e-3  | 3.35e-5  | 2.83e-2  | 1.13e-1  |
| 3.88 x 10^8  | 2.03e-3  | 4.73e-7  | 2.43e-4  | 1.10e-6  | 5.26e-3  | 1.09e-2  |
| cpu seconds  | 3.47     | 3.77     | 3.64     | 3.64     | 4.94     | 7.50     |

Per node touched, neither sampler beats vanilla CFR on Leduc: external sampling
ends about 2.6 times more exploitable and outcome sampling about 5 times. They
do something else well. Each iteration is cheap, so they start learning before a
single full pass has finished, and their cost per iteration doesn't grow with
the tree, which is what matters once a game is too big to walk. CFR+ and DCFR
are in another league on a game this small: after the same work CFR+ is about
4,000 times less exploitable than vanilla CFR. Linear CFR, which keeps negative
regrets and only reweights them, stalls on Leduc; Brown and Sandholm saw the
same kind of game dependence (it was poor on Goofspiel). The Kuhn chart is in
[docs/img/kuhn.svg](img/kuhn.svg), and the raw curves are in `docs/data/*.csv`.

## Predictive CFR+

CFR+ picks its next strategy by regret matching on the accumulated regrets.
Predictive CFR+ (Farina, Kroer and Sandholm, "Faster Game Solving via
Predictive Blackwell Approachability", AAAI 2021) guesses that the next
iteration's instantaneous regret will be the same as the last one and matches
on the sum instead:

```
R_t       = [R_{t-1} + r_t]^+              accumulated, as in CFR+
x_{t+1}  ~  [R_t + r_t]^+                  matched on the prediction
average     weighted by t^2
```

PDCFR+ (Xu et al., "Minimizing Weighted Counterfactual Regret with Optimistic
Online Mirror Descent", IJCAI 2024) does the same on top of DCFR+, which is
DCFR with negative regrets clipped to zero like CFR+:

```
R_t       = [R_{t-1} d(t-1) + r_t]^+       d(t) = t^alpha / (t^alpha + 1)
x_{t+1}  ~  [R_t d(t) + r_t]^+
average     weighted by t^gamma
```

with alpha = 2.3 and gamma = 5 from the paper's grid search; DCFR+ uses alpha
= 1.5, gamma = 4. All of them update the two players in turn.

In `Cfr.Make` this takes two extra arrays: the instantaneous regrets of the
pass in progress, summed over the histories of each infoset, and those of the
last pass, which they replace when the pass ends. The stored regrets are already multiplied by d(t) at the
end of each pass (that is how the existing DCFR discount works), so matching
on stored + last is exactly the paper's [R_t d(t) + r_t]^+ without a second
copy of R. The subgame solver goes the other way: its regret store holds the
predicted regrets themselves, R d(t) + r, and keeps R d(t) and r on the
side. After
a pass, the new instantaneous regret is the store minus both, and the store is
rewritten. None of the matching code (buckets, suit folding, float32 storage,
pruning) had to change, because it only ever reads the store.

`cfr-solver compare --algorithms cfr+,dcfr,dcfr+,pcfr+,pdcfr+` runs any subset
on the same budget of nodes touched, and `cfr-solver subgame -a ...` does the
same for hold'em spots. Exploitability of the average strategy:

| game, budget                      | cfr+     | dcfr     | dcfr+    | pcfr+    | pdcfr+   |
|-----------------------------------|---------:|---------:|---------:|---------:|---------:|
| Kuhn, 10,000 iterations           | 9.63e-6  | 2.39e-5  | 1.01e-5  | 2.36e-11 | 2.36e-16 |
| Leduc, 3,000 iterations           | 3.67e-5  | 1.62e-5  | 1.49e-5  | 1.02e-4  | 1.36e-4  |
| Leduc, 100,000 iterations         | 4.73e-7  | 1.10e-6  | 5.62e-7  | 2.42e-8  | 3.26e-12 |
| Liar's dice, 3,000 iterations     | 1.56e-5  | 4.28e-6  | 1.78e-5  | 1.01e-4  | 1.61e-4  |
| river (% of pot), 20,000 iter.    | 2.32e-5  | 8.70e-6  | 6.74e-6  | 3.79e-5  | 6.09e-5  |
| turn (% of pot), 600 iterations   | 1.61e-2  | 4.89e-3  | 4.63e-3  | 1.84e-2  | 1.63e-2  |

![Average strategy on Leduc, predictive and discounted variants](img/leduc-modern.svg)

The Kuhn, Liar's dice, river and turn curves are in `docs/*-modern.svg`, with
the raw numbers in the matching CSV files.

On Kuhn poker prediction wins outright: PDCFR+ reaches machine precision in
about 9,000 iterations. On Leduc the predictive variants start behind and
overtake later. At 3,000 iterations PDCFR+ is eight times worse than DCFR; at
100,000 it is 340,000 times better. Xu et al. describe the same shape on Leduc
(slower at first, ahead after about 10,000 iterations), and the crossover here
is between 3,000 and 26,000 iterations. On Liar's dice at 3,000 iterations, the
limit river at 20,000 and the limit turn at 600 (a 203 MB tree, 4,330 decision
nodes), DCFR and DCFR+ stay ahead and the predictive variants are among the
slowest, which matches Farina et al.'s own
finding that DCFR beats PCFR+ on Leduc and on river endgames at the budgets
they plotted. Which method is fastest depends on the game and on how long it
runs.

**The last iterate.** The table above is about the average strategy, which is
what CFR's guarantee covers. `compare --last` tracks the current strategy
instead, and here the predictive variants do something the others don't:

![Current strategy on Leduc](img/leduc-last.svg)

After 100,000 iterations on Leduc the current strategy of PCFR+ is 1.7e-15
from equilibrium and PDCFR+ 5.0e-16, while CFR+, DCFR and DCFR+ hover between
6.9e-4 and 3.0e-3 and improve only slowly. On Kuhn the current strategy of PCFR+
is exactly an equilibrium (exploitability 0 in floating point) after 5,000
iterations. Regret matching without prediction tends to circle around the
equilibrium (Farina et al. 2023 study when RM+ is unstable); the prediction
damps the circling. For the predictive variants the
current strategy ends up better than the average, which is still dragged
down by early iterations.

**Optimistic FTRL with dilated entropy.** As a baseline that is not CFR at
all, `Dilated` runs follow-the-regularized-leader directly on the sequence
form (Farina, Kroer and Sandholm, "Optimistic Regret Minimization for
Extensive-Form Games via Dilated Distance-Generating Functions", NeurIPS
2019). The regularizer is the dilated entropy, sum over infosets j of
x_parent(j) times the negative entropy of the local strategy at j. Its argmax
against a utility vector has a closed form computed bottom-up: at each infoset
the local strategy is a softmax of eta times (utility of the action plus the
values of the infosets just below it), and the infoset's value, a log-sum-exp
divided by eta, is passed up to its parent sequence. Optimism adds the last
gradient once more before solving. A property test checks the closed form
against random strategies and small perturbations of it on a hand-built
four-infoset treeplex, so the softmax recursion is checked as a maximizer, not
against itself.

With the same weight on every infoset it is far behind CFR+ on averages: on
Leduc with eta = 3 it ends at 4.9e-5 against CFR+'s 4.7e-7 after the same
work, and eta = 10, 30 and 100 did worse. Optimism matters for the last
iterate: on Kuhn, optimistic FTRL with eta = 1 has a current strategy 2.9e-14
from equilibrium after the work of 5,000 CFR+ iterations (10,000 of its own,
since it updates both players in one pass), while plain FTRL with the same
step is still 0.25 away. Farina et al. use per-infoset weights on the regularizer
to get their convergence bounds, which this version leaves out.

## Tuning discounted CFR

DCFR has three knobs: alpha discounts positive regrets, beta negative ones,
and gamma weights the average. `cfr-solver landscape -g GAME -n N` runs every
combination of alpha in {0.5, 1, 1.5, 2, 2.5, 3, 4, inf} and gamma in
{0, ..., 6} for beta = -inf (DCFR+), beta = 0 and beta = 1, plus PDCFR+ over
the same (alpha, gamma) grid, 229 runs in all, spread over OCaml domains.

![Discounting grid on Leduc](img/landscape-leduc.svg)

On Leduc after 20,000 iterations (above), both DCFR panels have a flat
valley: every alpha from 1.5 up and every gamma from 1 up lands within a
factor of five of the panel's best cell, 1.3e-6 for DCFR+ at alpha 1.5 and
gamma 3, and 1.5e-6 for beta = 0 at alpha 2 and gamma 3. The defaults sit in
it (DCFR 6.0e-6, DCFR+ 1.3e-6). Two choices are bad in every panel: alpha =
0.5, which discounts positive regrets so hard that the solver keeps
forgetting what it learned, and gamma = 0, a plain average that keeps the
full weight of the first iterations. Keeping negative regrets with beta = 1
costs more than two orders of magnitude (its best cell is 3.2e-4). PDCFR+ is
the one panel with a slope instead of a valley: exploitability keeps falling
as gamma grows, and its best cell, alpha 2 and gamma 6 at 2.0e-8, beats the
paper's (2.3, 5) at 5.1e-8 on this game.

The ranking depends on the budget. After 2,000 iterations the same grid puts
PDCFR+'s best cell (1.4e-4) six times behind the best DCFR cell (2.4e-5);
after 20,000 it is 66 times ahead. On Liar's dice after 1,000 iterations the
DCFR panels win (best 6.3e-5 at alpha 2, beta 0, gamma 2, against 9.2e-5 for
the default) and PDCFR+ gets no better than 3.3e-4. On Kuhn after 1,000
iterations PDCFR+ with alpha at least 2 and gamma 6 is between 8.6e-16 and
4.1e-15, ten orders of magnitude below any DCFR setting. The other two grids
are [docs/img/landscape-kuhn.svg](img/landscape-kuhn.svg) and
[docs/img/landscape-liars.svg](img/landscape-liars.svg), with the numbers in
the CSV files next to them.

---

[All write-ups](README.md) · Next: [Exact equilibria](exact.md)
