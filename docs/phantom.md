# Phantom tic-tac-toe

Tic-tac-toe where neither player sees the other's marks. On your turn you
pick a cell; if it is free your mark goes there and the turn passes, if the
opponent already holds it the move fails, you learn that the cell is taken,
and you pick again. Nobody is told how many attempts the other side needed.
These are the classical rules of Lanctot et al. (2012) and of OpenSpiel's
`phantom_ttt` with its default observation type. A player's information set
is the list of its own attempts with their outcomes, packed into one integer
(base 2n + 1, one digit per attempt), so the tree never has to exist: the
solvers expand it as they go. `Phantom.grid` builds any board up to nine
cells with lines of length k, which gives small versions to test on.

## Sizes

The full game has 19,934,533,171 histories, so walking it to count
information sets is out. `Phantom.index` counts them through each player's
beliefs instead: a depth-first search over one player's own attempts that
carries the set of opponent mark sets still consistent with what that player
has seen. A failed attempt keeps the sets containing the cell, a success keeps
the others, and the opponent's turn extends every surviving set by one legal
mark that does not complete a line or fill the board. Since the order in which
the opponent placed its marks never matters again, a set of bitmasks is the
whole belief state. On the small boards these counts match a brute-force walk
of the generic game tree exactly, and the history count comes from a memoized
walk over (marks, marks, known, known).

```
$ cfr-solver phantom --sizes --abstraction fosf,foi,fos,foe
3x3-3: 19934533171 histories, 9829101024 terminal
  infosets 3683314 + 2307355 = 5990669
  infoset-action pairs 6384801 + 5772465 = 12157266
  (1.1 s)
  fosf 2976593 infosets, 6664770 pairs
  foi  513077 infosets, 1180938 pairs
  fos  60619 infosets, 175136 pairs
  foe  12389 infosets, 47946 pairs
```

Lanctot et al. give |H| about 10^10 and 11,695,314 infoset-action pairs for
the full game. I get 12,157,266, 3.9% more. Their imperfect-recall
abstractions show the same pattern: FOE (a player remembers only its view of
the board) has 47,818 pairs in their Table 1 and 47,946 here, FOI 1,147,530
against 1,180,938. Two of their numbers do not fit my reading of the
abstractions at all (FOSF 9,347,010 against 6,664,770, FOS 1,484,168 against
175,136), and I could not find their code, so the gap is unexplained. The
rules in their text are the ones implemented here.

## Solving it

`Phantom_mccfr` runs outcome-sampling and external-sampling MCCFR over the
integer keys, with regrets and strategy sums in two flat float arrays and a
hash table from key to offset, so the 6 million information sets fit in a few
hundred megabytes.

The exact best response is the interesting part. A best responder's
information set is a set of histories, one per opponent sequence consistent
with what it has seen, and after any of its actions the next information set
is the same for all of them (it observes nothing during the opponent's turn).
So the best response is a search over the responder's own sequences that
carries a frontier of (opponent infoset, opponent marks, opponent reach)
triples: an action splits the frontier into worlds where the cell was taken
and worlds where it was free, and the opponent's turn expands every world
through the opponent's policy. Each history is touched once. The opponent's
infosets get dense ids from the same belief search, with child ids for every
(cell, outcome), so the inner loop is array lookups with no hashing, and the
frontiers live in per-depth buffers so it does not allocate. The nine first
moves run on separate domains.

One exact best response on the full 3x3 game takes about 30 s per player on
16 domains (31.7 s for the first player and 26.6 s for the second against the
uniform policy, which never prunes a branch). The first version kept the
frontier as lists of records and looked every policy up in a hash table, and
had not finished the first player after ten minutes. Dense ids took it to
369 s and 52 s, and reusing the frontier buffers (the loop stopped
allocating, so OCaml 5's stop-the-world minor collections stopped stalling
all 16 domains) to the numbers above. The uniform policy is 0.7887
exploitable (the two best responses earn 0.953125 and 0.624339).

```
$ cfr-solver phantom --sampling os,es -n 60000000,10000 --exact --csv docs/data/phantom.csv --svg docs/img/phantom.svg
```

![Exact exploitability of OS and ES MCCFR in phantom tic-tac-toe](img/phantom.svg)

| | iterations | nodes touched | infosets stored | seconds | exploitability |
|---|---:|---:|---:|---:|---:|
| outcome sampling | 10,000,000 | 163,572,370 | 1,162,248 | 48.9 | 0.0651 |
| outcome sampling | 60,000,000 | 982,968,332 | 1,867,107 | 297.0 | 0.0152 |
| external sampling | 1,000 | 130,337,890 | 3,413,220 | 42.7 | 0.0857 |
| external sampling | 10,000 | 1,277,297,813 | 3,638,235 | 409.8 | 0.0221 |

Per node touched, outcome sampling is ahead the whole way and it only ever
stores 1.9 million of the 6 million information sets, where external sampling
fills 3.6 million in its first thousand iterations because every one of the
walker's actions is explored. The seconds are training time only; each
exploitability point is a full best response. The `vs_uniform` column of the
CSV is a sampled average over 4,000 games against a uniform player (standard
error about 0.012), which climbs from 0.46 at a million iterations to 0.56 for outcome sampling and to
0.61 for external sampling as exploitability falls.

## Imperfect recall

Lanctot et al. (2012) used phantom tic-tac-toe to show that CFR on an
abstraction that forgets part of the history can still have bounded regret
in the full game, as long as the abstraction is well-formed. `Phantom.abstract`
implements their four abstractions as maps on information-set keys:

- FOSF forgets the order of the failures inside a turn. Well-formed.
- FOI keeps the sequence of failures and the sequence of successes but not how
  they interleave.
- FOS keeps the order of failures and only the set of successes.
- FOE keeps only the view: which cells are mine and which I know are theirs.

`--abstraction` trains on the abstract keys and the best response still plays
the full game, so the numbers below are full-game exploitability, not regret
in the abstraction (Lanctot et al. plot the sum of average regrets).

```
$ cfr-solver phantom --sampling os --abstraction perfect,fosf,foi,fos,foe -n 30000000 --per-decade 1 --exact --csv docs/data/phantom-recall.csv --svg docs/img/phantom-recall.svg
```

![Full-game exploitability of OS MCCFR on four imperfect-recall abstractions](img/phantom-recall.svg)

| abstraction | infosets stored | after 10^6 | after 10^7 | after 3x10^7 |
|---|---:|---:|---:|---:|
| perfect recall | 1,606,059 | 0.2124 | 0.0651 | 0.0325 |
| FOSF | 987,147 | 0.2185 | 0.0563 | 0.0333 |
| FOI | 354,370 | 0.1872 | 0.0834 | 0.0504 |
| FOS | 50,100 | 0.1734 | 0.0406 | 0.0405 |
| FOE | 12,191 | 0.1303 | 0.0462 | 0.0551 |

FOSF tracks perfect recall to the end with 39% fewer tables, which is what
well-formedness promises. The three that are not well-formed learn faster at
first, since every sample lands on far fewer tables, and then stall: FOS is
flat from 10^7 on and FOE gets worse between 10^7 and 3x10^7. Lanctot et al.
see the same split (regret that stops shrinking for FOI, FOS and FOE), though
my FOS is much smaller than theirs, so it may not be the same abstraction. FOE ends 70% more exploitable than perfect
recall from 0.8% of the memory.

## Abrupt rules

In OpenSpiel's abrupt version, used by Rudolph et al. (2025) and the MIT
6.S890 course challenge, a failed move ends the turn. The opponent can then
fail too, and whether it can depends on which of my marks it has already
found, so the belief search tracks (opponent marks, opponent knowledge)
pairs instead of mark sets. `--abrupt` switches every part over.

```
$ cfr-solver phantom --abrupt --sizes
3x3-3-abrupt: 27115470835 histories, 13578403440 terminal
  infosets 14482810 + 8827459 = 23310269
  infoset-action pairs 21802017 + 20608065 = 42410082
  (13.3 s)
```

The history count fits the "approximately 27 billion" game states in the MIT
handout. The game is four times larger in information sets, the uniform
policy is less exploitable (0.6193: best responses earn 0.847140 and
0.391529), and outcome sampling gets it to 0.1808 after 10^6 iterations,
0.0850 after 10^7 and 0.0417 after 3x10^7 (414,752,486 nodes, 193 s), storing
2.0 million of the 23.3 million information sets (`docs/data/phantom-abrupt.csv`).

## Faster sampling

Outcome sampling divides each sampled payoff by the probability of reaching
it, so most of its error is variance. `Phantom_mccfr` now runs it in the
baseline-corrected form of VR-MCCFR (Schmid et al. 2019). Each node returns
an estimate of its value: for the sampled action a with sampling probability
q(a), `b(a) + (u(a) - b(a)) / q(a)`, and `b(c)` for every other action, then
the node's value is the strategy-weighted sum. Any baseline b that is fixed
before the sample keeps the estimate unbiased. A good one makes the
correction small. With b = 0 it is plain outcome sampling: on 2x3-3 and 1x5-3
the rewrite reproduces the old sampler's exploitability to 12 digits after
20,000 iterations from the same seed.

The baseline is learned: after each visit, `b <- b + 0.5 (u - b)` for the
sampled action. By default this update runs before the node uses b, so the
sample corrects against a baseline that already moved halfway toward it.
That breaks the "fixed before the sample" condition: the training estimate is
biased, by an amount proportional to how far b is from the true value, so
the bias fades as the baselines converge. The next section measures this
against the textbook order. Frozen estimates (`estimate`) never update b and
stay exactly unbiased. Keyed on the information set it barely helped at first and
then hurt (2x3-3, mean exploitability over four seeds: 0.0172 against 0.0195
for plain after 20,000 iterations, 0.0084 against 0.0020 after 200,000),
because the value behind an
information set depends on where the opponent's hidden marks are. Keyed on
the history it works. A history is the pair of attempt sequences, hashed into
a fixed table of 2^B slots with a tag per slot. A collision only makes the
baseline worse, never biased, so the table can be much smaller than the
19.9 billion histories. On abrupt 2x3 after 20,000 iterations, 20,000 frozen
root estimates have variance 2.43 without the baseline and 0.0001 with it.

The other levers are the ones that made CFR fast: regret matching+
(`rmplus`), linear averaging (`lin`), and discounting in sampled form, as in
Pluribus's Linear MCCFR. Every K iterations the solver applies one step of
DCFR's rule with K iterations as the unit, so `linear:K` multiplies regrets
and averages by T/(T+1) at the T-th step and `dcfr:K` uses (1.5, 0, 2).

```
$ cfr-solver phantom -n 30000000 --at 1000000,3000000,10000000,30000000 --exact --baseline-bits 24     --variants "os=plain,os linear=linear:10000,vr=history:0.5,vr+ lin=history:0.5/rmplus/lin,vr linear=history:0.5/linear:10000,vr dcfr=history:0.5/dcfr:10000"     --csv docs/data/phantom-vr.csv --svg docs/img/phantom-vr.svg
```

![Exact exploitability of outcome-sampling variants in 3x3 phantom tic-tac-toe](img/phantom-vr.svg)

| | 10^6 | 10^7 | 3x10^7 | s at 3x10^7 |
|---|---:|---:|---:|---:|
| os | 0.2073 | 0.0667 | 0.0363 | 156 |
| os linear | 0.1908 | 0.0365 | 0.0252 | 205 |
| vr | 0.1866 | 0.0478 | 0.0206 | 196 |
| vr+ lin | 0.1738 | 0.0197 | 0.0093 | 246 |
| vr linear | 0.1355 | 0.0179 | 0.0105 | 215 |
| vr dcfr | 0.1295 | 0.0112 | 0.0072 | 254 |

The baseline alone takes 3x10^7 iterations from 0.0363 to 0.0206. It also makes the CFR+
and DCFR tricks pay off: without it, regret matching+ with linear averaging
was worse than plain at 10^6 (0.278 against 0.207) and DCFR steps every
10,000 iterations were too (0.248), because sampled regrets are so noisy that
flooring or halving the negative ones throws away signal. With the baseline,
DCFR reaches 0.0112 at 10^7, lower than plain outcome sampling at 3x10^7, in
half the time. An iteration costs 25% more with the baseline and up to 60%
more with the discount passes on top.

One seed is not much, so I ran two more at 10^7: plain 0.0635 and 0.0675,
history baseline with DCFR steps 0.0122 and 0.0128. Under the abrupt rules
the gain is smaller. The same variant gets 0.1204, 0.0444 and 0.0262 at
10^6, 10^7 and 3x10^7 against plain's 0.1808, 0.0850 and 0.0417, in 289 s
instead of 193 s.

## Predictive baselines and the update order

Davis, Schmid and Bowling (2020) replace the running average with a
predictive baseline. On the way back up, after a node's regrets change, the
solver recomputes that node's strategy and sends up a second value: the
estimate under the updated strategy, with the sampled child's own predicted
value and the stored baselines for the rest. That value replaces the
baseline of the parent's sampled action outright. A baseline equal to the
true value gives an estimate with no variance, and the paper proves the
predictive update gets there under public outcome sampling once every
outcome has been sampled. `Predictive { bits }` keys it on the history
table like `History`, and the `predictive` variant part selects it.

Three ways to learn a history baseline, regret matching+ with linear
averaging, mean exploitability over six seeds after 50,000 iterations:

| | 2x3-3 | abrupt 2x3-3 |
|---|---:|---:|
| eager average (the default) | 0.00043 | 0.0678 |
| late average (`late`) | 0.00335 | 0.1034 |
| predictive | 0.00114 | 0.0892 |
| no baseline | 0.00261 | 0.1532 |

"Eager" is the order the solver has used since baselines went in: update b,
then correct against it. "Late" is the textbook order, which keeps every
training estimate unbiased. On 2x3-3 the unbiased average is worse than no
baseline at all. Predictive is 3x better than late. Eager wins by another
2.6x. Writing the eager estimate out explains it: with rate r the sampled
action's correction becomes `(r + (1 - r)/q) (u - b)` instead of
`(u - b)/q`, so the importance weight that blows up the variance is shrunk
toward 1, and the price is a bias proportional to `u - b` that goes away as
the baselines converge. Running predictive in the eager order drops the
importance weight entirely and was 4x worse than predictive (2x3-3: 0.0047),
so `create` rejects that combination.

On full 3x3, one seed:

| | 10^6 | 3x10^6 | 10^7 |
|---|---:|---:|---:|
| eager average, rm+ lin | 0.1383 | 0.0653 | 0.0267 |
| late average, rm+ lin | 0.2528 | 0.1559 | 0.0585 |
| predictive, rm+ lin | 0.2198 | 0.1295 | 0.0448 |
| predictive, dcfr:10000 | 0.1888 | 0.1039 | 0.0338 |

These ran with the default 2^22-slot table; the eager average with DCFR
steps got 0.0112 at 10^7 with 2^24 slots in the table above. The order holds
at full size: predictive beats the unbiased average and the eager average
beats both. On these boards the lower variance is worth more than the bias,
which is real (the generic sampler's tests catch it) but shrinks as the
baselines converge.

Why do abrupt rules gain less? My guess was that the abrupt game's longer
failure chains leave more sampled histories seen for the first time, with
baselines still at zero. The solver now counts table lookups, misses (a slot
that holds another history or nothing) and evictions, and the `phantom`
command prints both rates per checkpoint. Share of lookups between 3x10^6
and 10^7 iterations that missed, with the eager average and DCFR steps:

| slots | 3x3 misses | evictions | abrupt misses | evictions |
|---|---:|---:|---:|---:|
| 2^16 | 0.263 | 0.263 | 0.218 | 0.218 |
| 2^18 | 0.189 | 0.189 | 0.154 | 0.154 |
| 2^20 | 0.122 | 0.122 | 0.100 | 0.099 |
| 2^22 | 0.068 | 0.060 | 0.067 | 0.055 |
| 2^24 | 0.044 | 0.019 | 0.052 | 0.019 |
| 2^26 | 0.037 | 0.005 | 0.047 | 0.005 |

Misses minus evictions are histories never seen before: at 2^26, 3.2% of
lookups on the classical board and 4.1% under abrupt rules. That gap is too
small to explain the difference. The table size matters a lot below 2^24:
abrupt 3x3 at 10^7 iterations reaches 0.0801 with 2^20 slots (plain outcome
sampling: 0.0850), 0.0444 with 2^24 and 0.0411 with 2^26. So the table is
not the limit either, and why abrupt rules gain less is still open.

---

[All write-ups](README.md) · Next: [Auctions and general-sum games](auctions.md)
