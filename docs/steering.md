# Steering learners

## Steering learners to it

The LP gives the welfare-optimal EFCE, but learners left alone don't find it.
Zhang, Farina et al. (EC 2024) ask what a mediator has to pay no-regret
learners to steer them there. The setting is the mediator-augmented game: a
mediator draws recommendations, each player sees its own recommendation when
it reaches an infoset, and the direct strategy is to obey. A plan is an EFCE
exactly when obeying is a Nash equilibrium of that game.

`Mediator.game` builds the augmented game straight from the correlation plan,
with no decomposition into pure plans. Each player carries the last sequence
the mediator recommended to it. At an infoset I of player p the
recommendation is a with probability xi(rho_p a, rho_q) / xi(rho_p, rho_q),
where rho_q is the other player's recommended sequence. A player who
disobeys stops getting recommendations and its rho freezes at the trigger.
Both pairs are relevant because rho_p and rho_q end at infosets on the
current path. Products of the ratios telescope, so obeying reaches leaf z
with probability xi(z), and a deviation after trigger sigma reaches it with
xi(sigma, sigma_q(z)). Those are exactly the follow and deviation terms in the
LP's incentive rows. Each player's infoset is its original infoset plus the
recommendations it has seen.

`Steer` runs simultaneous CFR+ for both players in that game with
TrajectorySteer payments, which depend only on the leaf reached. If everyone
obeyed, each player gets alpha; if someone deviated, every player who obeyed
gets P. Payments are linear in leaf payoffs, so the learners' gradients are
the game's gradients plus alpha and P times the gradients of two indicator
games built once.

```
cfr-solver steer -g sheriff --items 3 --rounds 1 -n 10000 --pay 1,4,16
```

```
sheriff-3-2-1: SW-max EFCE 5.3165 (3.8861, 1.4304), exact LP 0.0 s
mediated game: 34 infosets (original 8), direct gains 0.000e+00 0.000e+00

average welfare
 iteration       cfr+   mediated        P=1        P=4       P=16
        10     2.7643     2.7643     3.2223     5.3300     4.5453
       100     1.3702     1.3702     1.6255     5.3015     5.1824
      1000     0.9450     0.9450     1.2810     5.3123     5.3030
     10000     0.8080     0.8080     1.2465     5.3160     5.3151

after 10000 iterations
              off avg   off last   paid avg  paid last
mediated    9.999e-01  1.000e+00  0.000e+00  0.000e+00
P=1         9.995e-01  1.000e+00  7.829e-01  7.831e-01
P=4         4.135e-03  0.000e+00  2.155e-01  2.000e-01
P=16        4.738e-04  0.000e+00  2.068e-01  2.000e-01
```

(Rows trimmed to one per decade; alpha = 0.1.)
"off" is the probability that some player disobeys.

Unpaid CFR+ in the augmented game matches CFR+ in the original game to every
printed digit. Both start uniform and recommendations change no payoff, so
every copy of an infoset gets the same update and the recommendation is never
used. P = 1 is too small here: Sheriff payoffs span about 18, and paying 1 to
the players who obeyed doesn't make obeying worth it. With P = 4 the current
profile obeys exactly from iteration 136 on (off-direct mass 0.1 at iteration
99), and the average welfare reaches 5.316 against the LP's 5.3165. What's
left is the cost of alpha: once everyone obeys, the mediator pays 2 alpha per
round. With `--decay` (alpha_t = 0.5 t^(-1/4)) the last round costs 0.1 and
the average 0.138 for P = 4.

![Welfare gap to the SW-max EFCE on Sheriff with three items](img/steer-welfare.svg)

![Average payment per round](img/steer-payments.svg)

The gap curves dip because the steered average passes through the optimum
on its way down: early rounds with off-direct play earn more than the
equilibrium. Two other cases are worth noting. On Chicken, unpaid learners
in the augmented game end up obeying (welfare 10.48 of the CE's 10.5,
against 9.33 for plain CFR+), but only by accident. The copies stay equal at
the mixed Nash point (1/3, 2/3) for about 100 iterations; that point is
unstable under CFR+, rounding differences between the copies grow, and the
dynamics split onto obeying. The Sheriff instance in the paper's experiments (one item, two rounds) is
the opposite: plain CFR+ already averages 4.998 of the optimal 5, so steering
has nothing to add there.

The mediated game passes an independent check: `Multi_br` best responses
against obeying gain nothing (exactly 0 with the exact LP, 2e-16 on the two-round
game) and their values equal the LP's, on Chicken and on Sheriff with one to
three items and one round, or one item and two rounds. A plan that puts all
weight on both players swerving in Chicken gives each player a gain of
exactly 1, the payoff of daring instead.

## The best equilibrium by learning

The LP above finds the SW-max EFCE exactly, but it stops scaling early: five
items in two rounds take 137 s and ten items were still running when I
stopped them after 15 minutes. Zhang et al.
(NeurIPS 2023) show that an optimal equilibrium is the minimax strategy of a
zero-sum game, so the same regret minimizers that solve poker can find it.
Fix a welfare threshold tau and let a mediator play against a deviator:

```
max over xi in Xi   min over lambda in the simplex, deviations y
    lambda_0 (welfare(xi) - tau) - sum over triggers t of lambda_t gain_t(xi, y_t)
```

The deviator either points at the objective or picks one trigger (a player
and a recommended sequence) together with a continuation strategy below it.
`gain_t` is that deviation's value minus the value of obeying, the two sides
of the LP's incentive row for the trigger. If some EFCE has welfare at least
tau, the mediator can hold the value at 0 or above; if none does, every plan
either misses the threshold or leaves some trigger with a positive gain, and
the value is negative. Bisection on tau finds the optimum, and every game in
the sequence has payoffs bounded by Sheriff's own range. `Optimal` builds the
game and runs the bisection; `cfr-solver optimal` prints the table below.

**Regret over correlation plans.** The deviator's side is easy: a simplex
over the objective and the triggers, and a CFR learner on the subtree below
each trigger's infoset. The mediator's side is the correlation-plan polytope
Xi, and there CFR doesn't apply directly: an entry xi(sigma1, sigma2) sits in
one constraint for each player, and the constraints form cycles. `Xi`
implements the construction of Farina, Ling, Fang and Sandholm (NeurIPS
2019). In a two-player game without chance moves, Xi can be written as a
chain of scaled extensions, `{1} <| X1 <| X2 <| ... <| Xn`, where each step
either splits an entry that is already filled over the actions of one infoset
(a simplex) or fills an entry as the sum of entries already filled (the
singleton {1}). Some of the polytope's constraints are redundant and the
order of the walk drops exactly those. At each relevant pair the walk extends
the player with at most one infoset that is connected to the other player's
next infosets, and without chance one of the two players always qualifies
(their Proposition 2). A regret minimizer for a scaled extension needs one
minimizer per piece: recommendations go forward through the chain and losses
come back through it, and if every step is a split this is exactly CFR.
`Xi.best` is the same backward pass with max instead of expectation, so the
best response over Xi is one linear pass. Sheriff with ten items and three
rounds has 33,633 relevant pairs and decomposes in 24 ms.

**Certificates.** Every ten iterations the solver evaluates the averages: the
deviator's best response to the mediator's average plan gives a lower bound
on the game's value, and the mediator's best response to the deviator's
average (one pass of `Xi.best`) gives an upper bound. A threshold counts as
feasible once the lower bound reaches -eps and infeasible once the upper bound
drops below 0, so no bisection step rests on a guess. With eps = 1e-4 no game
hit the 100,000-iteration cap.

```
cfr-solver optimal --items 1,2,3,5,10 --lp
cfr-solver optimal --items 1,2 --rounds 2 --lp
cfr-solver optimal --items 5,10 --rounds 2
```

| items | rounds | pairs | triggers | learned (smuggler, sheriff) | welfare | exact LP | Farina et al. | games | iterations | seconds |
|------:|-------:|------:|---------:|-----------------------------|--------:|---------:|---------------|------:|-----------:|--------:|
| 1 | 1 | 63 | 14 | (3.4999, 1.4999) | 4.99983 | 5 | (3.00, 2.00) | 16 | 2,360 | 0.03 |
| 2 | 1 | 91 | 18 | (7.9999, 1.9999) | 9.99983 | 10 | (8.00, 2.00) | 17 | 9,770 | 0.13 |
| 3 | 1 | 119 | 22 | (3.8885, 1.4297) | 5.31815 | 5.31646 | (3.89, 1.43) | 18 | 89,070 | 1.47 |
| 5 | 1 | 175 | 30 | (2.2850, 1.2595) | 3.54443 | 3.54260 | (2.28, 1.26) | 18 | 149,190 | 4.28 |
| 10 | 1 | 315 | 50 | (1.7621, 0.9329) | 2.69498 | 2.69347 | (1.76, 0.93) | 19 | 475,410 | 32.61 |
| 1 | 2 | 711 | 86 | (3.3333, 1.6666) | 4.99983 | 5 | (3.00, 2.00) | 16 | 2,580 | 0.24 |
| 2 | 2 | 1045 | 108 | (8.0000, 1.9999) | 9.99983 | 10 | (8.00, 2.00) | 17 | 5,040 | 0.65 |
| 5 | 2 | 2047 | 174 | (8.0006, 1.9994) | 10.00000 | 10 (137.5 s) | (8.00, 2.00) | 18 | 89,590 | 24.98 |
| 10 | 2 | 3717 | 284 | (7.2611, 1.8179) | 9.07905 | stopped after 15 min | (7.26, 1.82) | 19 | 219,340 | 131.64 |

"games" is the number of bisection steps and "iterations" their total. The
largest trigger gain of every returned plan is under 1e-4.

The plan that comes back is an eps-EFCE: no trigger gains more than eps, so
its welfare can sit a little above the exact optimum. Theorem 3.7 of the
paper bounds it from below by the optimum minus 2 eps, and from above it can't
beat the LP with every incentive row relaxed by eps. Both bounds hold on every
one-round row: three items give 5.31815 against an exact 5.31646 and a relaxed
5.32286, ten items 2.69498 against 2.69347 and 2.69740. The two-round game
with ten items, where I stopped the exact LP, lands on the published 9.08.

**Predictive regret matching.** Both sides run regret matching+ with
alternating updates and linear averaging, optionally the predictive variant
(Farina, Kroer and Sandholm 2021), which plays as if the last instantaneous
regret will repeat. At eps = 1e-4 plain regret matching+ is a bit quicker on
three items (60,470 iterations against 89,070 with `--plain`). Tighter
thresholds are where it matters. At tau equal to the exact optimum (420/79
for three items), where the game's value is 0, the gap between the
certificates after 100,000 iterations is 4e-7 with the predictive variant
and 1e-5 without. At eps = 1e-6 plain regret matching+ left five bisection
steps undecided at the 100,000-iteration cap, and since those count as
infeasible it ended at 5.316363, below the optimum minus 2 eps; the
predictive variant decided every step and ended at 5.316476 in 15.4 s.

**The direct Lagrangian.** The paper's other formulation is a single game,
welfare minus kappa times the largest trigger gain (with "no deviation" as an
option, so strict incentives aren't rewarded). It is exact once kappa passes a
critical multiplier, but the payoff range grows with kappa:

```
cfr-solver optimal --items 3 --penalty 4,16,64,256,1024 -n 100000
```

| kappa | lower | upper | welfare | max gain |
|------:|------:|------:|--------:|---------:|
| 4 | 12.818182 | 12.818182 | 15.000000 | 5.455e-01 |
| 16 | 8.481315 | 8.481320 | 10.624776 | 1.340e-01 |
| 64 | 5.318325 | 5.318690 | 8.099594 | 4.346e-02 |
| 256 | 5.316450 | 5.316485 | 5.316452 | 1.107e-08 |
| 1024 | 5.316062 | 5.316645 | 5.316358 | 2.891e-07 |

Up to kappa = 64 the penalty is worth paying: the plan gives up incentives
for welfare. At 256 the plan is an EFCE worth the optimum to
4e-6, and at 1024 the same 100,000 iterations leave a gap 17 times wider.
With max over triggers the critical kappa is large because a single
trigger's gain is weighted by how often its sequence gets recommended. The
chart below is the gap between the two certificates over iterations, all at
tau equal to the exact optimum for the thresholded runs.

![Gap between the certificates on three-item Sheriff](img/optimal-gap.svg)

**Coarser equilibria.** Nothing above is specific to EFCE except where the
triggers sit. In an EFCCE (Farina, Bianchi and Sandholm 2020) a player
decides to deviate on reaching an infoset, before seeing the recommendation
there, so the trigger is the infoset and the deviation is weighted by
xi(sigma(I), .) instead of xi(sigma*, .). In an NFCCE a player opts out
before the game starts: one trigger per player, rooted at all of its first
infosets. `--concept efcce,nfcce` (and `Efce_lp.solve ~concept`) switch both
the learner and the LP. The sets are nested, EFCE inside EFCCE inside NFCCE,
so the best welfare can only go up:

```
cfr-solver optimal --items 1,2,3,5,10 --concept efcce,nfcce --lp
cfr-solver optimal --items 5,10 --rounds 2 --concept efcce,nfcce
```

| items | rounds | EFCE | EFCCE | NFCCE |
|------:|-------:|-----:|------:|------:|
| 1 | 1 | 5 | 5 | 5 |
| 2 | 1 | 10 | 10 | 10 |
| 3 | 1 | 5.31646 | 7.91667 | 10.18868 |
| 5 | 1 | 3.54260 | 4.59402 | 10.25324 |
| 10 | 1 | 2.69347 | 3.23767 | 7.92780 |
| 1 | 2 | 5 | 5 | 5 |
| 2 | 2 | 10 | 10 | 10 |
| 5 | 2 | 10 | 10.00082 | 12.50013 |
| 10 | 2 | 9.07905 | 9.56689 | 13.63653 |

One-round values and the first two two-round rows are the exact LP's (the
learned ones agree within the eps bracket); the last two rows are learned
with eps = 1e-4 (the EFCE entry at five items is also the LP's 10). Ten items in one round take 4.4 s for EFCCE and 1.8 s for
NFCCE against 32.6 s for EFCE.

With three items the mediator gets 420/79 = 5.3165 if players can deviate
after seeing each recommendation, 95/12 = 7.9167 if they have to decide
before, and 540/53 = 10.1887 if they can only opt out at the start. The
coarse games are also much faster to learn: two triggers for NFCCE against
22 sequence triggers for EFCE.

---

[All write-ups](README.md) · Next: [Exploiting an opponent](exploiting.md)
