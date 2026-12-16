# cfr-solver

Nash-equilibrium strategies for imperfect-information games, computed in OCaml
with counterfactual regret minimization (CFR). It solves Kuhn poker, Leduc
hold'em, Liar's dice and Goofspiel with seven full-tree CFR variants (vanilla CFR, CFR+,
linear CFR, discounted CFR, DCFR+, and the predictive PCFR+ and PDCFR+), two
Monte Carlo ones (external and outcome sampling, plus public outcome sampling
with zero-variance baselines) and optimistic FTRL on the
sequence form as a baseline that is not CFR, runs
the Monte Carlo ones in parallel on OCaml 5 domains, and measures how far any
strategy is from equilibrium with an exact best response. For games up to
Leduc's size it also solves the sequence-form linear program in exact rational
arithmetic (its own bignums and simplex), so the game value comes out as a
fraction and a solver's gap can be measured with no rounding. Kuhn and Leduc also
come in three-player (or n-player) versions, where the full-tree variants and
external sampling run on a game signature with payoff vectors and progress is
measured as NashConv. Two of the three players can also team up against the
third, and the team's best correlated plan is solved exactly by column
generation. The same machinery covers sealed-bid auctions (first
price, second price and all-pay, with reserves, checked against the Bayes-Nash
bid functions and the discrete theorems in exact arithmetic) and an
interview-style market-making card game solved exactly, and Figgie gets a full
rules engine with exact Bayesian hand values, a field of bots and an MCCFR
agent trained on an abstraction of it, checked by a local best response that
quotes any price in any suit. Against a
known or observed opponent it computes restricted Nash and data-biased
responses, which trade exploitation for worst-case loss, and plays repeated
sessions that only risk what they have already won. PSRO grows populations of
responses and solves the game between them with a warm-started LP, replicator
dynamics or alpha-rank. Deep CFR and SD-CFR run on a neural network written
from scratch (reverse-mode autodiff, Adam, data-parallel training on domains).
It also builds card
abstractions (hand-strength buckets, optimal 1D k-means, k-medians under earth
mover's distance) and measures exactly what each one costs. For hold'em it
solves river and turn subgames over full ranges with a vectorized CFR on the
public tree, under fixed-limit or no-limit betting, and maps bet sizes that
are missing from the tree onto the ones that are there (action translation).
Turn trees fold suit-isomorphic river cards, can store regrets in 32-bit
floats, skip subtrees no opponent hand reaches or (with regret-based pruning)
no hand of the player acting would take, and can merge hands into
buckets (by E[HS^2] or by the earth mover's distance between distributions of
river hand strength) whose cost is measured in the exact tree. A turn solve can
serve as a blueprint whose rivers are re-solved one at a time, either unsafely
or with one of four gadgets (resolve, max-margin, and both again with reach
gifts) that keep it from getting more exploitable. On Kuhn and Leduc it also
plays by continual resolving, re-solving a gadget game at every decision with
CFR+ or the sampled solvers, and scores the strategy it plays exactly,
including DeepStack-style re-solves cut at the end of the round with an
exact or learned value function at the leaves.

![Exploitability against nodes touched in Leduc hold'em](docs/leduc.svg)

## In the browser

[louisbelot.github.io/cfr-solver](https://louisbelot.github.io/cfr-solver/) runs
the same OCaml code in your browser. The solver is compiled to JavaScript with
js_of_ocaml (a 178 KB worker in the release build) and runs in a web worker, so
the page stays responsive while it iterates. Pick Kuhn, Leduc, Liar's dice or
Goofspiel, any of the seven algorithms, and full passes or Monte Carlo CFR with
external or outcome sampling. Runs on the same game are drawn on one
exploitability chart, average strategy solid and last iterate dashed, against
iterations or against nodes touched. Pause stops a run without dropping it and
Resume carries it on, past the original target if you raise it. Clicking an
infoset shows its average strategy and cumulative regrets over the run, and the
last panel deals hands against the run's average strategy.

![The browser version on Leduc hold'em](docs/web.jpg)

The nodes-touched axis is the fair one for sampling. With seed 1 on Leduc,
2,000 CFR+ iterations touch 7.8 million nodes and reach 8.3e-5; 100,000
iterations of external sampling CFR touch 4.4 million and reach 0.040; 400,000
of outcome sampling CFR touch 6.3 million and reach 0.13. One full iteration
on Leduc is only 3,878 nodes, so at these budgets CFR+ is far ahead, and
sampling earns its keep on trees too big to sweep.

The second tab solves a fixed-limit hold'em river over full ranges with the
public-tree solver described under [Hold'em subgames](#holdem-subgames): any
board, pot, bet, raise cap and range strings. It charts exploitability as a
share of the pot, lists every public node with its action mix over the hands
that reach it, and for the selected node draws the 13x13 grid of hand classes.
Each cell fills to the share of that class still in the player's range at the
node (combos blocked by the board don't count) and splits by the average
strategy; clicking a cell lists its combos. The default spot (Qs Jh 8d 5c 2s,
pot 6, bets of 1, both ranges random) runs 1,000 DCFR iterations in 4.2 s in
the browser and ends at 0.00133% of the pot with the first player at -0.0822
chips, the numbers `cfr-solver subgame` prints for that spot.

![The river tab: public tree and hand grid](docs/web-river.jpg)

The worker gives the same numbers as the native build. PCFR+ on Leduc, for
example, reports an exploitability of 0.00126789 at iteration 568 in both, to
the six digits the page shows. In Node 24, 1,000 CFR+ iterations of Leduc take
about 0.26 s, best responses at every checkpoint included.

The page makes one thing easy to see that the CLI tables hide: on Kuhn poker the
last iterate of PCFR+ falls below 1e-12 by iteration 118 and reaches 1.4e-17 by
10,000, while vanilla CFR's last iterate is still 0.24 from equilibrium after
10,000 iterations (its average is at 0.0025).

To build it locally:

```
opam install js_of_ocaml-compiler js_of_ocaml
dune build --profile release ./web/worker.bc.js
node web/smoke.js _build/default/web/worker.bc.js
```

then serve `web/index.html`, `web/style.css`, `web/app.js` and
`_build/default/web/worker.bc.js` from one directory (a worker can't load from
`file://`). Plain `dune build` builds the worker too, so it needs js_of_ocaml;
`dune build @install` and `dune test` don't.

Two details. Checkpoints are geometric, each 25% later than the last (1, 2, 3,
4, 5, 7, 9, 12, ...), so a run of n iterations stores about 10 log10(n) of
them. Each checkpoint keeps the full average, current and regret tables for the
infoset history. When that would pass 4 million floats (Liar's dice with six
faces has 49,140 action slots, so 27 snapshots fit), every second snapshot is
dropped and from then on only every second checkpoint is kept, so the stored
ones always sit on an even lattice of checkpoints. And js_of_ocaml 6.4.1 crashes compiling the library in
separate-compilation mode (an assertion in its variable assignment pass), so
the web directory builds whole-program in every profile.

## Example

```
$ dune exec cfr-solver -- solve -n 10000
kuhn: 10000 iterations of cfr in 0.00 s
nodes touched   550000
game value      -0.055546 (player 0)
exploitability  2.318e-03

player 0
  J    p 0.792  b 0.208
  Jpb  p 1.000  b 0.000
  Q    p 1.000  b 0.000
  Qpb  p 0.449  b 0.551
  K    p 0.387  b 0.613
  Kpb  p 0.000  b 1.000

player 1
  Qp  p 1.000  b 0.000
  Qb  p 0.661  b 0.339
  Kp  p 0.000  b 1.000
  Kb  p 0.000  b 1.000
  Jp  p 0.665  b 0.335
  Jb  p 1.000  b 0.000
```

Each row is an information set: the player's card, then the moves so far
(`p` is check or fold, `b` is bet or call). So `Qpb` is player 0 holding the
queen after checking and facing a bet.

The output matches the theory. Kuhn poker has a one-parameter family of
equilibria: player 0 bluffs a jack with some probability alpha in [0, 1/3],
bets a king with 3 alpha and calls with a queen with alpha + 1/3. Here CFR
landed on alpha = 0.208, with the king bet at 0.613 (3 alpha = 0.623) and the
queen call at 0.551 (alpha + 1/3 = 0.541). Player 1's equilibrium is unique
(bluff a jack and call with a queen 1/3 of the time), and CFR gets 0.335 and
0.339. The game is worth -1/18 = -0.0556 to player 0.

`--json FILE` writes the strategy as JSON, `--trace FILE` writes
exploitability at 1, 2, 5, 10, 20, ... iterations as CSV, and `-a` picks the
algorithm (`cfr`, `cfr+`, `lcfr`, `dcfr`, `es`, `os`). The sampled ones take
`--seed`, `--domains D` to run on D domains (`--private` for the deterministic
mode below) and `-w lcfr|dcfr|cfr+` to discount them like the full-tree
variants.

## Leduc hold'em

Leduc is the standard next step after Kuhn: six cards (two each of J, Q, K),
two betting rounds with raises of 2 and 4, a public board card, and pairs
beating high cards. The rules follow OpenSpiel's `leduc_poker`. Suits never
matter, so the solver deals ranks and works with 288 infosets where OpenSpiel
has 936; the uniform policy's NashConv comes out at 4.747222, the value
OpenSpiel's tests use.

```
$ dune exec cfr-solver -- solve -g leduc -a dcfr -n 10000
leduc: 10000 iterations of dcfr(1.5,0,2) in 0.34 s
nodes touched   38780000
game value      -0.085606 (player 0)
exploitability  7.805e-06
```

Player 0 loses 0.0856 chips a hand at equilibrium, the value usually quoted for
Leduc. A few of the first-round decisions from that run (`c` is check or call,
`r` raise, `f` fold):

| infoset | meaning                              | f     | c     | r     |
|---------|--------------------------------------|------:|------:|------:|
| `J:`    | player 0 opens with a jack           |       | 0.928 | 0.072 |
| `K:`    | player 0 opens with a king           |       | 0.248 | 0.752 |
| `J:cr`  | player 0 checked a jack, faces a raise | 0.946 | 0.036 | 0.018 |
| `J:r`   | player 1 holds a jack, faces a raise | 0.819 | 0.126 | 0.055 |
| `K:c`   | player 1 holds a king after a check  |       | 0.000 | 1.000 |

Leduc's equilibrium is not unique, so another algorithm can land on different
mixes with the same value and exploitability.

## Liar's dice

Each player rolls one hidden six-sided die. Players take turns bidding a
quantity and a face ("2x3": at least two threes between both dice), each bid
higher than the last (more dice, or the same number of a higher face), until
someone calls `liar`. If the bid holds, the bidder wins 1, otherwise the
caller does. Sixes are wild, so they count toward any other face. These are
OpenSpiel's `liars_dice` rules with their default parameters, and the tree has
the same 24,576 infosets: one per die value and per set of bids made so far,
since bids only go up. `Liars_dice.game` builds any number of dice and faces,
with or without wilds; dice are dealt as sorted multisets with multinomial
weights, so two dice of six faces are 21 deals per player instead of 36.

```
$ dune exec cfr-solver -- solve -g liars -a dcfr -n 5000 --show 3: --show 4: --show 6: --show 3:1x6
liars-1d6: 5000 iterations of dcfr(1.5,0,2) in 39.92 s
nodes touched   2948770000
game value      -0.027132 (player 0)
exploitability  2.235e-06

  3:  1x3 0.698  1x4 0.233  1x5 0.070
  4:  1x4 0.930  1x5 0.070
  6:  1x3 0.279  1x4 0.312  1x5 0.408
  3:1x6  2x2 0.004  2x3 0.425  liar 0.571
```

The first player loses 7/258 (0.027132) a game. That number was checked
independently: a separate Python script, written from the rules rather than
from this code, builds the sequence-form linear program and solves it with
HiGHS. Every value it found sits within 1e-10 of a fraction with a small
denominator. The tests hold CFR to the variants up to 1 x 4, to 2 x 2 and to
-7/258; 2,000 DCFR iterations on 1 x 6 without wilds and on 2 x 3 give
-0.111111 and 0.061728.

| dice x faces | infosets | sixes (top face) wild | no wilds |
|-------------:|---------:|----------------------:|---------:|
| 1 x 2        | 32       | 1/2                   | 0        |
| 1 x 3        | 192      | 1/9                   | -1/9     |
| 1 x 4        | 1,024    | 1/16                  | -1/8     |
| 1 x 5        | 5,120    | 1/125                 | -3/25    |
| 1 x 6        | 24,576   | -7/258                | -1/9     |
| 2 x 2        | 768      | 7/8                   | 1/8      |
| 2 x 3        | 24,576   | 5/81                  | 1/81     |

With one die and no wilds the first player is behind whenever there are more
than two faces. With wilds the opener starts ahead, and the edge shrinks as
faces are added until it flips at six. The opening strategy shows the
equilibrium bluffing: a 3 opens 1x4 or 1x5 30% of the time, and a wild six,
which supports any face, spreads across 1x3, 1x4 and 1x5. Openings with a 1 and
a 2 come out identical: neither die backs any bid the strategy makes, so the
two hands are interchangeable.

The same six-algorithm comparison as for Leduc, with N = 2,000 (about 1.18
billion nodes touched; a full pass over the tree is 294,877 nodes):

![Exploitability against nodes touched in Liar's dice](docs/liars.svg)

| Liar's dice, nodes | cfr     | cfr+    | lcfr    | dcfr    | es      | os      |
|-------------------:|--------:|--------:|--------:|--------:|--------:|--------:|
| 10^6               | 5.11e-1 | 7.81e-1 | 7.81e-1 | 7.81e-1 | 2.34e-1 | 4.45e-1 |
| 10^7               | 2.44e-1 | 7.94e-2 | 9.35e-2 | 6.49e-2 | 5.47e-2 | 1.63e-1 |
| 10^8               | 4.90e-2 | 2.77e-3 | 5.50e-3 | 1.44e-3 | 1.13e-2 | 5.72e-2 |
| 1.18 x 10^9        | 7.11e-3 | 3.31e-5 | 5.39e-4 | 1.27e-5 | 2.40e-3 | 9.76e-3 |
| cpu seconds        | 19.5    | 17.2    | 16.6    | 16.8    | 32.9    | 73.1    |

Here external sampling ends three times less exploitable than vanilla CFR on
the same work, where on Leduc it ended 2.6 times worse. A likely reason: the tree is
wide and shallow (up to 12 bids at a node, at most 13 moves deep), so a
sampled iteration that walks every action of one player and one action of
the other skips most of it, and the 36 deals average out quickly. DCFR is
again the best full-tree method, 2.6 times ahead of CFR+ at the end.

## Goofspiel

Goofspiel, or the game of pure strategy, is the standard simultaneous-move
benchmark. Each player holds cards 1 to N and a third suit, also 1 to N, is
the prize deck. Every turn a prize card is turned up, both players bid a card
from their hand at the same time, the higher bid takes the prize's value in
points and a tie discards it. `Goofspiel.game` follows OpenSpiel's
`goofspiel`: the prize deck can be descending, ascending or shuffled (then
each upcard is a chance node), scoring is win/loss (+1, -1, 0 for a draw) or
points (the difference in points won, which is zero-sum), and in the default
imperfect-information variant a player never sees the other's bids, only
whether each turn was won, lost or tied. With `reveal` both bids are shown
after each turn. The simultaneous bid is encoded as player 0 then player 1,
with player 1's infoset leaving out the pending bid.

The last turn has one card per hand, so it is played automatically. That
detail matters for matching published sizes: the 5-card descending game has
2,124 infosets and the 4-card shuffled one 3,608, the counts D'Orazio et al.
(2020) give for OpenSpiel's implementations. Counting the forced last
decision would give 9,948 for the first one.

```
$ dune exec cfr-solver -- compare -g goofspiel --algorithms cfr,cfr+,dcfr,pcfr+,es,os -n 10000 --svg docs/goofspiel.svg
goofspiel-5: exploitability of the average strategy by nodes touched

       nodes       cfr      cfr+      dcfr     pcfr+        es        os
     1000000 3.428e-01 1.773e-01 1.376e-01 1.179e-01 7.846e-02 1.586e-01
    10000000 9.684e-02 5.223e-03 3.953e-03 3.546e-03 2.302e-02 4.713e-02
   100000000 2.502e-02 2.311e-04 2.128e-04 1.473e-05 8.155e-03 1.392e-02
   538620000 9.567e-03 3.451e-05 3.446e-05 4.729e-08 3.097e-03 3.972e-03
  iterations     20000     10000     10000     10000    766174  29923334
     cpu (s)      7.56      7.39      7.91      8.65     10.72     26.09
```

![Exploitability against nodes touched in 5-card Goofspiel](docs/goofspiel.svg)

PCFR+ pulls away: 4.7e-8 after
10,000 iterations, three orders of magnitude below CFR+ and DCFR, which end
level with each other. The game value is 0 for every variant since the players
are symmetric, and the exact sequence-form LP confirms it for three cards.

### Solving the open game by dynamic programming

When bids are revealed, the state after any number of turns is public: both
hands and the prize cards left. Ross (1971) wrote the value as a recursion over
those states, and Rhoads and Bartholdi (2012) used it to solve the game up to
13 cards. With V and Y the hands, P the prizes left and k the upcard,

    f(V, Y, P)    = average over k in P of f_k(V, Y, P)
    f_k(V, Y, P)  = value of the matrix game X_ij = k sign(V_i - Y_j)
                                              + f(V - V_i, Y - Y_j, P - k)

and f(V, V, P) = 0, f(V, Y, P) = -f(Y, V, P) by symmetry. `Gops` memoizes f
over bitmask triples and solves each matrix game as a linear program, in exact
rationals (the dense simplex behind `Meta_game.matrix`) or in floats (the
`Meta_lp` tableau). For a fixed prize order the average is over one upcard.

```
$ dune exec cfr-solver -- gops -n 5 --exact --win-loss
GOPS 5, random upcards: 1000 subgames stored, 0.02s, value -5.33e-16

bid       up 1    up 2    up 3    up 4    up 5
1       0.0470  0.1855  0.1182  0.1226  0.1123
2       0.8327  0.0000  0.1188  0.0735  0.0241
3       0.1203  0.7375  0.0000  0.1915  0.0000
4       0.0000  0.0770  0.7630  0.2043  0.0000
5       0.0000  0.0000  0.0000  0.4081  0.8636

exact: 0.50s, largest gap to the float table 1.05e-15
  upcard 1, bid 1: 0.0469887015, 254 / 256 digits
  upcard 1, bid 2: 0.8327260280, 257 / 258 digits
  upcard 1, bid 3: 0.1202852705, 257 / 258 digits
  upcard 1, bid 4: 0.0000000000, 1 / 1 digits
  upcard 1, bid 5: 0.0000000000, 1 / 1 digits

points-optimal profile in the open game (11.83s to export)
  goofspiel-5-random-open-points best response gains 0.000000 + 0.000000
  goofspiel-5-random-open best response gains 0.407424 + 0.406874
```

The table is Table 1 of Rhoads and Bartholdi to the last printed digit, and
the exact top-left entry is the fraction they print, 254 digits over 256; a
test compares every digit. Their worked example (queen and king left, 2 and 4
against ace and 3, king up) comes out as 313/25 = 12.52 with the high card
played 13/25 of the time. In floats the recursion takes 0.22 s for 6 cards,
2.1 s for 7 and 27 s for 8 (7,130, 50,764 and 363,146 subgames stored).

The two solvers check each other. `Gops.strategy` exports the recursion's
mixtures to the extensive-form open game, and the best response there, which
walks the game tree and knows nothing about matrix games, gains nothing
against it (NashConv under 1e-9 with shuffled and ascending 4-card decks and a
descending 5-card one).

The last two lines show what Rhoads and Bartholdi warn about: the recursion
maximizes expected points, which is not the same as maximizing the chance of
winning. Scored win/loss, a best response to the points-optimal profile gains
0.41 per game from either seat with 5 cards (0.40 with a descending deck, 0.28
with 4 cards), on a scale where a sure win is worth 1.

## Phantom tic-tac-toe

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

### Sizes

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

### Solving it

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
$ cfr-solver phantom --sampling os,es -n 60000000,10000 --exact --csv docs/phantom.csv --svg docs/phantom.svg
```

![Exact exploitability of OS and ES MCCFR in phantom tic-tac-toe](docs/phantom.svg)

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

### Imperfect recall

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
$ cfr-solver phantom --sampling os --abstraction perfect,fosf,foi,fos,foe -n 30000000 --per-decade 1 --exact --csv docs/phantom-recall.csv --svg docs/phantom-recall.svg
```

![Full-game exploitability of OS MCCFR on four imperfect-recall abstractions](docs/phantom-recall.svg)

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

### Abrupt rules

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
2.0 million of the 23.3 million information sets (`docs/phantom-abrupt.csv`).

### Faster sampling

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
$ cfr-solver phantom -n 30000000 --at 1000000,3000000,10000000,30000000 --exact --baseline-bits 24     --variants "os=plain,os linear=linear:10000,vr=history:0.5,vr+ lin=history:0.5/rmplus/lin,vr linear=history:0.5/linear:10000,vr dcfr=history:0.5/dcfr:10000"     --csv docs/phantom-vr.csv --svg docs/phantom-vr.svg
```

![Exact exploitability of outcome-sampling variants in 3x3 phantom tic-tac-toe](docs/phantom-vr.svg)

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

### Predictive baselines and the update order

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

## Playing the solver

`cfr-solver play -g GAME` solves the game with DCFR and deals hands against
the result, alternating seats unless `--seat` picks one. The prompt is the
infoset key, your private card or die followed by the public actions so far,
then the legal actions; type one or its number. After each hand every move is
listed with the infoset it was made from, so the bot's die or card shows up
there:

```
$ dune exec cfr-solver -- play -g liars --hands 1 --seed 3
liars-1d6: 2000 iterations of dcfr, exploitability 1.267e-05
game value of the bot's strategy: -0.0271 per hand to player 0

hand 1, you are player 0
1:    1x1 1x2 1x3 1x4 1x5 1x6 2x1 2x2 2x3 2x4 2x5 2x6
> 2
1:1x2,1x5    1x6 2x1 2x2 2x3 2x4 2x5 2x6 liar
> liar
  you 1x2   at 1:
  bot 1x5   at 5:1x2
  you liar  at 1:1x2,1x5
you lose 1, running total -1

1 hand, -1 total, -1.000 per hand
```

`Play.Make` is the same loop as a library function that takes the human's
choices as a callback, which is how the tests drive it: two copies of Kuhn's
equilibrium playing 200,000 sampled hands average -1/18 for player 0 to within
four standard errors.

## Three players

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

![NashConv against iterations in three-player Kuhn](docs/kuhn3.svg)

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

![NashConv against iterations in six-card three-player Leduc](docs/leduc3-6.svg)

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

![NashConv against iterations in eight-card three-player Leduc](docs/leduc3.svg)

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

### External sampling with three or more players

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

![NashConv against nodes touched in eight-card three-player Leduc](docs/es-leduc3.svg)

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

![NashConv against nodes touched in six-card three-player Leduc](docs/es-leduc3-6.svg)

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

![NashConv against nodes touched in four-player Leduc](docs/es-leduc4.svg)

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
### Baselines with three players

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

![NashConv by nodes touched in three-player Leduc, with and without baselines](docs/leduc3-vr.svg)

```
$ cfr-solver multi-es -g leduc3 -r es,vr-own,vr-pooled,vr-mean -b 1000000000 --start 10000000 --seeds 3 --csv docs/leduc3-vr.csv --svg docs/leduc3-vr.svg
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

### Without the tree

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

### Which equilibrium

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

### Two against one

`team` lets two players of three-player Kuhn share their payoff against the
third. Before the deal they can agree on a plan and draw from a shared random
device, but they cannot signal during the hand. The best they can guarantee
is the team-maxmin equilibrium with correlation (TMECor, Celli and Gatti
2018). The device makes the team's problem convex again: the team picks a
distribution over pairs of pure plans, and what is left is a zero-sum game
between that distribution and the adversary.

The solver is column generation over pairs of plans, as in Farina, Celli,
Gatti and Sandholm (2021). The restricted LP is the adversary's sequence-form
LP with one cut per column, and its value is a lower bound. The pricing step
finds the team's best joint pure response to the adversary's restricted
strategy, and its value is an upper bound. When pricing finds nothing better,
the restricted LP is re-solved in exact rationals and priced once more, and
the final distribution comes from the dual LP solved exactly, so the value is
a fraction.

Pricing is NP-hard in general, and in the paper it is a MIP. Here it uses
the deal: after it, each team member's infosets split into one group per
private card, and every leaf touches exactly one group of each member. A joint
plan is a local plan per card for each member, and the team's payoff is a sum
over card pairs of small tables. Branch and bound assigns one member's local
plans, and the other member best-responds card by card in closed form. The
bound is the smaller of two relaxations. Before the search, local plans that
are dominated against every surviving plan of the other member are dropped,
alternating sides until nothing changes. That pruning took one seat of
eight-rank Kuhn from 333 s to 0.4 s.

```
$ dune exec cfr-solver -- team
kuhn3: 48 infosets, dcfr 20000 iterations, nash conv 1.170e-08
adv       nash   nash-br   marg-br    tmecor   vs-nash  columns  support    secs
1      +0.0261   +0.0261   -0.0200   +0.0379   +0.1250       17        3    0.01
2      +0.0208   +0.0208   -0.0914   +0.0265   +0.1046       20        6    0.02
3      -0.0470   -0.0470   -0.1533   -0.0417   +0.1374       16        4    0.01
adversary 1: tmecor = 5/132
adversary 2: tmecor = 7/264
adversary 3: tmecor = -1/24
```

The columns are the team's value under DCFR's equilibrium (`nash`), what the
two Nash strategies guarantee against a best response (`nash-br`), what each
member's marginal of the TMECor distribution guarantees when they play it
independently (`marg-br`), the TMECor value, and the team's best coordinated
response to an adversary who keeps playing Nash (`vs-nash`). Correlation is
worth 0.005 to 0.012 a hand over Nash. The marginals on their own do worse
than Nash, so all of that comes from the shared device and not from better
individual play. An adversary stuck on its Nash strategy loses 0.10 to 0.14 a
hand to a colluding pair.

On twelve ranks the values are 0.066403, 0.037952 and -0.014013 (as fractions,
36004510169383/542214731615040 and so on), which match Table 2 of Farina et
al. to the four digits printed there. Each seat takes 3 to 7 s:

```
$ dune exec cfr-solver -- team -r 12 --svg docs/team-kuhn12.svg
kuhn3-r12: 144 infosets, dcfr 20000 iterations, nash conv 1.967e-04
adv       nash   nash-br   marg-br    tmecor   vs-nash  columns  support    secs
1      +0.0447   +0.0447   -0.0217   +0.0664   +0.3892       95       11    7.11
2      +0.0077   +0.0077   -0.0510   +0.0380   +0.1972       72       14    4.38
3      -0.0524   -0.0525   -0.1093   -0.0140   +0.3483       62        9    3.48
```

![Gap between the bounds of TMECor column generation on twelve-rank Kuhn](docs/team-kuhn12.svg)

The chart shows the best upper bound so far minus the restricted LP value.
Gaps below 1e-9 are left off, so each curve stops one column before the
bounds meet.

### Without the device

`tme` takes the device away. Each member now mixes on their own, so the team
plays a product of two independent strategies, and the best it can guarantee
is the team-maxmin equilibrium (TME, von Stengel and Koller 1997). Write the
adversary's best response as the dual of its sequence-form LP. With member
plans x and z, adversary sequences s and leaf weights w (chance times team
payoff), the team solves

```
max v_root  s.t.  (E^T v)_s <= sum over leaves under s of w * x_i * z_j   for every s
                  x in member a's treeplex,  z in member b's treeplex
```

The right-hand side is bilinear in x and z, so the problem is nonconvex.
Zhang and An (2020) solve it as a MILP over a digit-by-digit discretization
of one member's plan. Here it is spatial branch and bound over an LP
relaxation.

The relaxation replaces every product x_i z_j by a variable W_ij and adds the
cuts you get by multiplying one member's treeplex equalities by the other
member's sequence variables (RLT): each row of W is member b's treeplex
scaled by x_i, and each column is member a's treeplex scaled by z_j. A product
of two plans satisfies this, and so does any mixture of products, so the root
bound can never be below TMECor. On four-rank Kuhn it equals TMECor at every
seat. Pairs of sequences whose root infosets never meet at a leaf (same card,
for one) can always be filled in with x_i z_j without touching any other row,
so they are left out: 384 W variables per seat instead of 1,024, about 600
rows.

Branching is on member a's sequences only. A box l <= x_i <= u becomes
l z_j <= W_ij <= u z_j for every j, which together with the flow rows is the
McCormick envelope, and once the box shrinks to a point row i of W is forced
to x_i z. The variable to branch on is the one with the largest
payoff-weighted gap between W_ij and x_i z_j, split at its relaxed value so
that both children contain the current point and stay feasible. Lower bounds
come from the relaxation's x: member b best-responds (an LP against the
adversary), then member a, and so on until nothing improves. At the end the
best pair is rounded to fractions and both one-sided LPs are solved in exact
rationals, so the lower bound printed is an exact guarantee and the
certificate is checked against the adversary's exact best response.

The relaxations are very degenerate: zero right-hand sides everywhere and many
redundant flow rows. The tableau simplex with Dantzig pricing and the
lexicographic ratio test stalled at 20,000 pivots on about one node in seven,
and in floats its phase one sometimes drifted to objective values with the
wrong sign. `Lp.bound_float`
fixes that in three steps. It shifts every variable by a small distinct amount
(x = x' - d), so the right-hand sides become b + Ad, which keeps redundant
equalities consistent. It runs the primal simplex with a Harris ratio test,
which prefers large pivots among near ties. Then it puts the true b back
through the basis inverse (the columns of the starting basis) and finishes
with a dual simplex. If that last pass gives up, the basis is still dual
feasible, so b^T y is still a valid upper bound. That was enough to make
every node solve, but each one still started from scratch.

Nodes now start from their parent. `Flp` is a float-only copy of the tableau
simplex: unboxed `float array` rows, a sparse pivot over the nonzeros of the
pivot row, Harris ratio tests in both the primal and the dual, and an `add`
that appends rows to an optimal tableau. A child differs from its parent by
one side of a box, which is new rows l z_j <= W_ij (or W_ij <= u z_j) for one
x_i. Each new row is reduced against the current basis, its slack enters the
basis with a possibly negative value, the old basis is still dual feasible,
and the dual simplex repairs it, in about 10 pivots on average where a cold
solve takes about 1,200. Open nodes keep their parent's tableau frozen in
sparse form; a node whose snapshot was dropped restarts from the root's
tableau with all of its box rows added at once. At most 48 snapshots are kept
and the one dropped first belongs to the open node with the lowest bound,
which best-first search would reach last. Thawing a snapshot means
rebuilding a dense 1,100 by 2,300 array, about 36 ms, while the dual simplex
itself takes 2 ms, so the node that just branched keeps its dense tableau,
and if the next node popped is one of its children it is used directly. Ties
in the best-first queue go to the newest node, which makes that happen more
often: 41 s to 33 s on the middle seat.

Before a node's answer is used it gets checked. After the dual
simplex says optimal, a primal pass makes sure no reduced cost has drifted
negative (the bound is only valid if the final basis is dual feasible), and
the point is checked against every original row. If a row is off by more
than 1e-7, the basic values are recomputed as B^-1 b from the original right
hand sides (the starting slack columns of the tableau hold B^-1) and the dual
simplex runs again. When the dual simplex finds a row with no entering
column, the multipliers in that row are replayed against the original rows
as a Farkas certificate before the node is called empty. Anything that fails
these checks falls back to the old solver.

Two changes to the search itself. The split point is 0.75 x_i plus 0.25 of
the box midpoint instead of x_i, as in Couenne's balanced rule: splitting
exactly at the relaxed value made some boxes very thin on one side. On the
middle seat that is the difference between a gap of 4.6e-6 after 800 nodes
and a closed gap at 679. Strong branching (`--strong K`) solves both children
of the K largest-error candidates and keeps the one with the largest product
of bound drops (Achterberg, Koch and Martin 2005). With K = 4 the middle seat
closes in 167 nodes instead of 679 but took 160 s and 255 s in two runs
against 33 s: eight child solves per node cost more than the nodes they
save, so the default is K = 1.

```
$ dune exec cfr-solver -- tme --svg docs/tme-kuhn.svg
kuhn3: dcfr 20000 iterations, nash conv 1.170e-08, gap 1.000e-06

adv    nash-br       tme    tme-up    tmecor     price      root   nodes    warm   pivots     secs
1     +0.02612  +0.03646  +0.03646  +0.03788   0.00142  +0.03788      17      16      699     0.09
2     +0.02083  +0.02368  +0.02368  +0.02652   0.00283  +0.02652     679     665     7334    32.69
3     -0.04696  -0.04167  -0.04167  -0.04167   0.00000  -0.04167       3       2     1233     0.10

adversary 1: tme >= 7/192
adversary 2: tme >= 1897794158031362601219479/80134213299811439534407680
adversary 3: tme >= -1/24
```

![Gap between the bounds of the TME branch and bound on four-rank Kuhn](docs/tme-kuhn.svg)

The middle seat went from 1,389 nodes and 1,079 s to 679 nodes and 33 s, and
the answer changed. The old run reported TME 0.0236763 with an upper bound
within 1e-6 of it, but the new certificate guarantees 0.0236827 (checked by
`Team.guard`, an exact backward pass over the adversary's tree), 5e-6 higher.
So the old upper bound was wrong. The old run didn't record which node went
wrong. The likely culprit is its dual simplex, which stopped as soon as no row
was infeasible and never checked the reduced costs: if some had drifted
negative in floats, the basis was feasible but not optimal and its value sat
below the true node bound. The old search also left pruned nodes out of the
final upper bound, which can only cost up to the gap. Two runs now bracket
the value: plain branching proves TME in [0.0236827, 0.0236836] and strong
branching [0.0236821, 0.0236830], so TME is between 0.023682695 and
0.023682973.

`price` is TMECor minus TME, what the device is worth (Basilico et al. 2017
call the ratio the price of uncorrelation; with values near zero and of either
sign the difference reads better). With the adversary last the device is worth
nothing: TME is exactly -1/24, the same as TMECor. With the adversary first it
is worth 0.0014 (TME 7/192 against 5/132), and with the adversary in the
middle 0.0028. Measured against the Nash family, independent play keeps 88%,
50% and 100% of what correlation gains at the three seats, so a pair of
colluders without any shared randomness still takes most of it.

With the adversary last, the relaxation is tight at the root and the
members' plans from it are already optimal, so the solve takes three nodes.
With the adversary first, 17. The middle seat is the hard one: the gap falls
below 1e-3 at node 37, 1e-4 at node 202 and 1e-5 at node 448. The chart
stops each curve at the last node that branched.

Five ranks is where it stops being cheap. Zhang and An (2020) solve TME
exactly this way round (adversary last) with a MILP over a digit-by-digit
discretization (IARAMDT, CPLEX), and report 3K5 within 1e-3, 1e-4, 1e-5 and
1e-6 of the payoff range (6, so 0.006 to 0.000006 absolute) in 19 s, 319 s,
649 s and 2,460 s. Here, `tme -r 5 --adversary 3 --gap 6e-6 --limit 6000`
gets under 0.006 at node 13 but after 6,000 nodes and 1,291 s the gap is
still 7.3e-4: TME is in [-0.03191, -0.03118]. Only 3,332 nodes started from
their parent. The tree is wide, the cache holds 48 snapshots, and a node
that lost its snapshot restarts from the root. The relaxation is also weaker: unlike four
ranks, the root bound (-0.02477) is above TMECor (-0.02519) and TME is well
below it, so the device is worth at least 0.006 with the adversary last at
five ranks, where at four it was worth nothing.

## Convergence

`cfr-solver compare -g GAME -n N --svg FILE` runs the six algorithms below on
the same budget of work (`--algorithms` picks others) and plots
exploitability of the average strategy. Work is
counted in nodes touched, because an iteration means very different things: a
full-tree pass over Leduc visits 1,939 nodes, an external-sampling iteration
about 45 and an outcome-sampling one about 16. The budget is what N iterations
of an alternating full-tree variant cost (vanilla CFR updates both players in
one pass, so it gets 2N iterations). The chart at the top is Leduc with
N = 100,000, about 388 million nodes; dashed lines are the sampled methods.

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
[docs/kuhn.svg](docs/kuhn.svg), and the raw curves are in `docs/*.csv`.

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

![Average strategy on Leduc, predictive and discounted variants](docs/leduc-modern.svg)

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

![Current strategy on Leduc](docs/leduc-last.svg)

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

## Exact equilibria

`cfr-solver exact` writes the sequence-form linear program (Koller, Megiddo
and von Stengel 1996) for each player and solves it with a simplex in exact
rational arithmetic. There is no GMP dependency: `Bigint` is sign-magnitude
with 30-bit limbs (Knuth's algorithm D for division) and a fast path for
numbers that fit in one machine word, and `Rat` keeps fractions in lowest terms
with the gcd tricks from Knuth 4.5.1. The two LPs, max over x of min over y and
the reverse, must give the same value exactly, and the solver fails loudly if
they don't.

```
$ cfr-solver exact -g leduc
leduc: 337 + 337 sequences, 144 + 144 infosets, 966 payoff entries (0.00s)
exact LP: 0 + 0 exact pivots, 0.27s
value      -1454920850547486749701863871533/16995463438839962469905132501930
           = -0.085606424078
nash conv  0
```

That is the -0.085606 usually quoted for Leduc. The small Liar's dice variants
come out as the fractions in the published tables, and the test suite checks
each one. Times are for both LPs. The first column is the dense exact
tableau, the second the exact revised solver below starting from a dense float
tableau, the third the same solver starting from the sparse float simplex. The
last two were timed back to back.

| game | sequences per player | exact tableau | dense float start | sparse float start | value |
|---|---:|---:|---:|---:|---:|
| Kuhn | 13 | 0.00 s | 0.00 s | 0.00 s | -1/18 |
| Leduc, 2 ranks | 155 | 0.03 s | 0.02 s | 0.02 s | 0 |
| Leduc | 337 | 22.84 s | 0.73 s | 0.27 s | -0.085606424078 |
| Liar's dice 1x2 | 31 | 0.00 s | 0.00 s | 0.00 s | 0 |
| Liar's dice 1x2 wild | 31 | 0.00 s | 0.00 s | 0.00 s | 1/2 |
| Liar's dice 1x3 | 190 | 0.02 s | 0.02 s | 0.02 s | -1/9 |
| Liar's dice 1x3 wild | 190 | 0.03 s | 0.02 s | 0.02 s | 1/9 |
| Liar's dice 1x4 | 1021 | 0.42 s | 0.45 s | 0.32 s | -1/8 |
| Liar's dice 1x4 wild | 1021 | 59.01 s | 0.97 s | 0.65 s | 1/16 |
| Liar's dice 2x2 | 766 | 0.46 s | 0.30 s | 0.25 s | 1/8 |
| Liar's dice 2x2 wild | 766 | 0.25 s | 0.09 s | 0.09 s | 7/8 |

Sequence-form LPs are very degenerate (most right-hand sides are zero). The
solver runs in two stages. A sparse float revised simplex finds a basis first.
It is the float twin of the exact one described below: `Flu` factors the basis
in floats with threshold pivoting (a pivot has to be at least a tenth of the
largest entry in its column, and the Markowitz count picks among those), basis
changes go into an eta file, and pricing is devex. Every <= row's right-hand
side is pushed out by a different amount around 1e-7, which breaks the ties
that make the simplex stall, and a Harris ratio test prefers large pivots among
near ties. A >= row is left alone, since pushing its right-hand side up would
tighten it. Optimal and unbounded are only declared on values recomputed from
the factorization, never on the running updates. The float answer is then
thrown away and only the basis is kept. `Lu` factors that basis matrix in exact rationals
(sparse Gaussian elimination with Markowitz pivoting, ties broken toward the
entry with the fewest bits), and two triangular solves give the exact primal
x_B = B^-1 b and the exact duals y = c_B B^-1. If x_B >= 0 and every reduced
cost c_j - y A_j is <= 0, the basis is optimal and the value is certified
exactly, whatever happened in floating point. This is the basis verification
of QSopt_ex (Applegate, Cook, Dash and Espinoza 2007). On every game in the
table the float basis passes, so the exact stage is two factorizations and
four solves, and most of the time is the float pass.

When the basis fails the check, an exact revised simplex carries on from it.
If the basis is dual feasible, the dual simplex restores primal feasibility.
Otherwise the dual simplex runs on an artificial cost (0 on basic columns, -1
on the rest), which makes any basis dual feasible, until x_B >= 0, and the
primal simplex finishes with the real costs. Pricing is Dantzig's in both,
falling back to Bland's rule after 50 degenerate pivots in a row. Basis
changes are kept as a product of eta matrices and the basis is refactored
every 32 pivots. `Lp.resume` starts this simplex from any basis, which is how
the tests reach it: random LPs with mixed rows solved from a random set of
columns, and a 24 by 24 transport problem that needs more than 32 pivots, all
against the old dense rational tableau, which stays as `--cold`.

Before, the float basis was pivoted into a dense rational tableau, about 700
full-row pivots with fractions growing at every step, and on 1x4 wild the
basis came out infeasible and the exact solve restarted cold. Without the
float start, Leduc did not finish in 15 minutes.

With the exact equilibrium in hand, `--iterations` runs CFR, CFR+, DCFR, PCFR+
and PDCFR+ and evaluates each average strategy exactly: every infoset's float
probabilities are read as exact binary fractions, normalized, and the best
response is a backward pass over the treeplex in rationals.

![Exact exploitability of CFR variants on Kuhn](docs/exact-kuhn.svg)

Float and exact best responses agree to three digits down to about 1e-13. Below
that they drift apart (PDCFR+ at 10,000 iterations: 2.36e-16 by the float best
response, 1.88e-16 exactly), but the exact curve flattens in the same place.
From 5,000 to a million iterations PDCFR+ wanders between 5.3e-17 and 7.5e-16
exactly, and PCFR+ flattens between 7.5e-16 and 2.9e-15 after 200,000. The floor is
in the strategy itself, which is accumulated and normalized in doubles, and
not in the float best response that measures it.

## Sealed-bid auctions

`Auction` models first-price, second-price (Vickrey) and all-pay auctions with
private values. Values and bids are the integers 0 to x, each bidder's value is
uniform and independent, and a tie at the top is either split evenly or voids
the sale (the two rules in Rasooly and Gavidia-Calderon's "The importance of
being discrete"). An optional reserve makes every bid below it a pass. These
games are general-sum, so they run on the n-player signature, and every number
below is NashConv.

Building the tree is wasteful here: each bidder only sees their own value, so
the game is a Bayesian game and the expected payoff of bid b for value v has a
closed form. For bidder i, take the other bidders' bid distributions. A
polynomial in z, multiplied out one rival at a time as P(bid < b) + P(bid = b) z,
gives the probability that exactly k rivals tie at b and all others are below.
The share of the item won is then the sum of those coefficients divided by
k + 1 (split ties) or just the k = 0 term (void ties), and every rule fits
u(v, b) = v W(b) - pay(b), with pay(b) = b W(b) for first price, b for all-pay,
and the expected highest rival bid (floored at the reserve) for second price.
That costs O(x n^2) per bidder instead of a tree with (x + 1)^(2n) leaves. The
evaluator is a functor over a field, so the same code runs in floats inside the
solver and in exact rationals for certificates. A regret-matching solver on
top of it follows the full-tree n-player CFR iterate for iterate (tested for
four rules and algorithms), and checks against an explicit tree of the same
game for values and best-response gains.

The discrete theorems come out exactly in rational arithmetic:

- Second price: bidding your value is an exact equilibrium for every tie rule
  and reserve tried, and a best response to random opponents. With two bidders
  the revenue is exactly E[min of two values].
- First price, two bidders, void ties: enumerating every symmetric pure
  strategy with b(v) <= v leaves exactly floor(v/2) and ceil(v/2), for x = 2
  to 7 (their Proposition 2).
- First price, three bidders, void ties: no symmetric pure equilibrium for
  x = 4, 5, 6 (Proposition 3).

CFR+ does find equilibria where the pure search says there are none. With
three bidders and values 0 to 12 under void ties, self-play with one shared
strategy converges to a symmetric mixed equilibrium: values 3, 6, 9 and 12 bid
exactly 2v/3, and the others mix between the two neighbouring bids. Value 4
bids 2 with probability 0.242641, which is 3 sqrt(2) - 4: bidding 2 wins when
both rivals bid 0 or 1 (3 of 13 types each), bidding 3 also beats rivals who
bid 2 (4 + p types), so indifference needs 2 (3/13)^2 = ((4 + p)/13)^2. An
irrational mix like this cannot come out of a rational LP, but the iterate's
exact NashConv, computed in rationals from its doubles, is 9e-16. Run
without the shared strategy, CFR+ instead lands on asymmetric equilibria in
the void-tie games, whose last iterate has an exact NashConv of 0 (two bidders
with values 0 to 10, and three with 0 to 6). With split ties it stalls: on two
bidders and values 0 to 10, the average of CFR+ and DCFR sits near 1.6e-4 of
the top value from 10,000 to 100,000 iterations, and linear and vanilla CFR
near 5e-4. No-regret dynamics only promise a coarse
correlated equilibrium in general-sum games, and here the product of the
marginals is not quite Nash.

```
$ cfr-solver auction --top 12 --bidders 3 --void --symmetric -n 20000 --exact
exact      nash conv of the last iterate 9.122910e-16
           bidder 0, v = 1: 0 w.p. 0.500000, 1 w.p. 0.500000
           bidder 0, v = 4: 2 w.p. 0.242641, 3 w.p. 0.757359
           bidder 0, v = 7: 4 w.p. 0.348469, 5 w.p. 0.651531
           bidder 0, v = 10: 6 w.p. 0.392305, 7 w.p. 0.607695
```

On a grid of 101 values, symmetric CFR+ reproduces the continuous Bayes-Nash
bid functions: (n - 1)/n v for first price, and (n - 1)/n v^n for all-pay.

![Bid functions against theory](docs/auction-bids.svg)

```
$ cfr-solver auction-bids --svg docs/auction-bids.svg
auction           nash conv  error, v>=1/4    revenue     theory
first price, 2     1.20e-04         0.0066     0.3326     0.3333
first price, 3     1.20e-04         0.0067     0.4996     0.5000
first price, 5     1.03e-04         0.0160     0.6669     0.6667
all-pay, 2         1.37e-04         0.0125     0.3309     0.3333
all-pay, 5         3.29e-04         0.0278     0.6655     0.6667
```

NashConv and the bid error are in units of the top value.

The error column is the largest gap between the mean bid and the theory for
values above a quarter of the top. Below that, with five bidders, a value
almost never wins (P(win) is about (v/x)^4), so its bid hardly moves anyone's
payoff and CFR+ leaves it near where it started. Revenue, which is what those
bids add up to, lands on (n - 1)/(n + 1) for all five auctions, the revenue
equivalence theorem showing up in the numbers.

Moving the reserve shows Myerson's optimal auction: for uniform values the
revenue-maximizing reserve is 1/2 whatever the number of bidders, and first
and second price earn the same at every reserve.

![Revenue against the reserve](docs/auction-reserve.svg)

```
$ cfr-solver auction-reserve --svg docs/auction-reserve.svg
first price, 2   best reserve 0.500, revenue 0.4089 (at r = 0: 0.3303)
second price, 2  best reserve 0.500, revenue 0.4121 (at r = 0: 0.3293)
first price, 3   best reserve 0.450, revenue 0.5262 (at r = 0: 0.4964)
second price, 3  best reserve 0.500, revenue 0.5293 (at r = 0: 0.4997)
theory: best reserve 0.5, revenue 0.4167 (n = 2), 0.5312 (n = 3)
```

The continuous curve is 2n/(n + 1) (1 - r^(n+1)) - (1 - r^n), checked against
a Simpson integral of the first-price bid function with a reserve. The
discrete grid of 41 values sits slightly under it, and its peak is flat
enough that three bidders under first price land on 0.45 instead of 0.5.

The solver loop is plain float code over the closed form. Moving the rival
marginals out of the functor (where every float is boxed), caching the current
strategies and replacing a float fold in regret matching with a loop took
5,000 iterations at 101 values from 6.9 s to 1.55 s with two bidders and from
41.6 s to 5.9 s with five, with bit-identical output.

## Exact equilibria of general-sum games

The sequence-form LP only works when one player's gain is the other's loss.
Auctions are not zero-sum, and CFR on two bidders with split ties stalls
around 1.6e-4 of the top value. `Lemke` solves the general-sum case exactly:
the Nash conditions of a two-player game in sequence form are a linear
complementarity problem (Koller, Megiddo and von Stengel 1996), and Lemke's
algorithm follows a path of almost-complementary bases to a solution.

The path is the one of von Stengel, van den Elzen and Talman (2002). Both
players start by best-responding to a prior pair of strategies (x0, y0). The
extra variable z0 mixes the prior into what each player faces:

```
E x + e z0 = e          F y + f z0 = f
E'p - A y - (A y0) z0 >= 0   _|_  x >= 0
F'q - B'x - (B'x0) z0 >= 0   _|_  y >= 0
```

At z0 = 1 everyone plays against the prior; the algorithm pivots until z0
leaves the basis, and then x and y are realization plans in equilibrium.
With a completely mixed prior the equilibrium is normal-form perfect. Payoffs
are shifted negative first, which rules out a secondary ray. The tableau is
dense and exact (`Rat`); p and q are free and never leave; ties in the ratio
test are broken lexicographically on the rows of B^-1 B0, which perturbs the
starting point and makes every pivot well defined even when the start is
degenerate (most sequences sit in the basis at level zero). Each answer is
certified by an exact best response for both players: both gains must be 0.

On zero-sum games it reproduces the LP values in far fewer pivots, but each
pivot is a dense rational one and there is no float warm start, so it is
slower than the LP:

| game | LP time | Lemke pivots | Lemke time | value |
|---|---|---|---|---|
| Kuhn | 0.00 s | 13 | 0.00 s | -1/18 |
| Leduc, 2 ranks | 0.02 s | 167 | 4.82 s | 0 |
| Liar's dice 1x3 | 0.02 s | 37 | 0.14 s | -1/9 |
| Liar's dice 2x2 | 0.30 s | 143 | 3.54 s | 1/8 |
| Liar's dice 1x4 | 0.43 s | 87 | 3.38 s | -1/8 |

(`cfr-solver exact -g GAME --lemke`; the Liar's dice rows are the no-wild
variants.)

The split-tie auction that CFR could not finish takes 9 pivots:

```
$ cfr-solver auction-lemke --top 10
first-n2-x10: 122 + 122 sequences
uniform prior: 9 pivots, 0.60 s, nash conv 0, revenue 138707/43681, equilibrium 1
   v  bidder 0                      bidder 1
   ...
   6  3                             3
   7  3:8/19 4:11/19                3:8/19 4:11/19
   8  4                             4
   9  4                             4
  10  4:9/19 5:10/19                4:9/19 5:10/19
```

The equilibrium mixes at v = 7 and v = 10 with weights in nineteenths, which
no-regret averaging only approaches slowly. The NashConv of 0 comes from
`Auction.Exact`, a separate evaluator. With `--priors K` it also starts from K
random priors: on x = 10 with split ties all of them land on the same
equilibrium, while x = 8 with void ties gives four different ones (revenues
176/81, 8/3 and 212/81 among them).

`Bidding` generalizes the auction to any joint prior over two signals and
any value function, which covers three classic departures from the symmetric
private-values model (`cfr-solver bidding --case CASE --top X`):

- Asymmetric bidders (Maskin and Riley 2000): values on 0..8 against 0..4.
  At a value of 3 the weak bidder bids 1 or 2 (mean 1.667) where the strong
  one bids 1. First price raises 233/135 = 1.726 against 14/9 = 1.556 for
  second price; at x = 12 it is 2.681 against 2.385.
- Affiliated private values (Milgrom and Weber 1982): density proportional to
  x + s0 s1, which is log-supermodular (a test checks every pair of points).
  Second price raises more, as the linkage principle says: 3.883 against
  3.558 at x = 8 and 4.927 against 4.591 at x = 10.
- The wallet game (Klemperer 1998): both bidders value the prize at s0 + s1.
  Bidding 2s is an exact second-price equilibrium on the grid. Bidding the
  naive E[V | s] in first price, against the equilibrium, earns -0.358 per
  auction: winning is bad news about the other signal. In second price the
  naive bidder still makes 1.395 against 1.481, since the price is set by the
  other bid.

## Correlated equilibrium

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

![EFCE gap on Sheriff](docs/efce-sheriff.svg)

The trigger dynamics fall at least as fast as the 1/sqrt(T) the theory promises. CFR+ does better
on all three games, and the reason is visible in the values: its iterates
settle on a Nash equilibrium, and a Nash equilibrium is an EFCE. Nothing
guarantees that (CFR only controls external regret, which gives coarse
correlated equilibria), but on these small games it happens. Vanilla CFR's
gap is not monotone on Sheriff: 9.9e-02 at 1,778 iterations, 1.96e-01 at
5,623, 3.3e-02 at 10,000.

### The mediator's best equilibrium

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

### Steering learners to it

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

![Welfare gap to the SW-max EFCE on Sheriff with three items](docs/steer-welfare.svg)

![Average payment per round](docs/steer-payments.svg)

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

### The best equilibrium by learning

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

![Gap between the certificates on three-item Sheriff](docs/optimal-gap.svg)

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

### Battleship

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

### The correlation DAG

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

### Coarse correlation and sampled play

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

![EFCE gap of sampled play on Shapley's game](docs/cce-shapley.svg)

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

![EFCCE gap on two-round Sheriff](docs/cce-sheriff.svg)

## A market-making game

Trading interviews like "make me a market on the sum of these cards". `Market`
turns that into a two-player zero-sum game small enough to solve exactly. Deal
cards from a deck 1..k without replacement: one to the maker, one to the taker,
and optionally a hidden card that nobody sees but that counts in the sum S. The
maker quotes a market of fixed width w around an integer mid m (bid m - w/2,
ask m + w/2), and the taker, who sees their own card and the quote, buys at the
ask, sells at the bid or passes. With `--rounds 2` the taker then quotes back
and the maker trades, so the second quote can use what the first trade gave
away. Because the game is zero-sum the whole toolkit applies: CFR, the exact
best response, and the sequence-form LP in rationals.

The interesting part is the quote itself. A maker who quotes their fair value
E[S | own card] tells the taker exactly which card they hold. With a deck of
three cards and zero width that maker loses 2/3 per hand (worked out by hand in
the tests), while the equilibrium maker loses 1/3. On a bigger deck the
equilibrium pools almost every card onto two quotes and swaps them on
purpose:

```
$ cfr-solver market --cards 8 --hidden 1 --width 3 -n 2000
market-8h1-w3, 2000 iterations of dcfr in 0.71s
maker value     -0.312245 per hand (nash conv 7.42e-06)
revealing quote -0.482143
uninformed      -0.357143

maker's first quote:
  card  1  fair 11.00  quotes 13:0.74 14:0.26
  card  2  fair 11.71  quotes 14:1.00
  card  3  fair 12.43  quotes 13:1.00
  card  4  fair 13.14  quotes 13:1.00
  card  5  fair 13.86  quotes 14:1.00
  card  6  fair 14.57  quotes 14:1.00
  card  7  fair 15.29  quotes 13:1.00
  card  8  fair 16.00  quotes 13:0.26 14:0.74
```

A 2 quotes high and a 7 quotes low, so seeing 14 tells the taker little about
which side of fair the maker is on. "Uninformed" quotes the middle of the range
whatever the card, and the equilibrium beats it too: the card is worth
something, as long as the quote does not give it away. Without a hidden card
the two often tie exactly: on a six-card deck they agree at widths 1, 2 and 4
to 6, and differ only at width 0 (a loss of 1.1667 against 1.2000) and width 3
(0.1574 against 0.1667).

![Maker's loss against quoted width](docs/market-width.svg)

```
$ cfr-solver market-width --cards 10 --hidden 1 --widths 10 -n 2000
width  equilibrium    revealing   uninformed
    0      -1.9202      -2.1611      -1.9667
    1      -1.4603      -1.6944      -1.5056
    2      -1.0558      -1.2750      -1.1000
    3      -0.7263      -0.9250      -0.7556
    4      -0.4408      -0.6167      -0.4889
    5      -0.2318      -0.3861      -0.2722
    6      -0.0870      -0.2056      -0.1222
    7       0.0000      -0.0806      -0.0500
    8       0.0000      -0.0194      -0.0000
    9       0.0000      -0.0000      -0.0000
   10       0.0000      -0.0000      -0.0000
```

The equilibrium maker breaks even from a width of 7, one tick before the
uninformed one and two before the revealing one. Since the taker can always
pass, the maker's value is never positive here; the width is the price of the
taker's information. With `-n 0` the sweep solves the LP exactly instead: the
six-card numbers above are exact, but on eight cards with a hidden card the LP
handled widths 0 to 2 in seconds and then ran for more than nine minutes on
width 3 without finishing, so the larger sweeps use DCFR, whose NashConv after
2,000 iterations is below 1e-5.

## Figgie

Figgie is Jane Street's trading card game. `Figgie` implements its rules: a
40-card deck with one 12-card suit, two 10-card suits and one 8-card suit
(12 equally likely decks), the goal suit being the other suit of the 12-card
suit's colour, a $200 pot from equal antes, $10 per goal card at the end and the
rest of the pot to whoever holds the most goal cards (split on ties). The
market is one best bid and one best offer per suit. A new bid has to beat the
current one, a bid at or above the offer trades at the offer's price, one card
per trade, and every trade cancels all quotes in all suits, as in the real game.
Time runs in ticks, and in each tick every player acts once in a random order.

What a hand is worth comes out exactly. The likelihood of a dealt hand under
deck d is the product of C(n_s, h_s) over suits, so the posterior over the 12
decks is a few multiplications, and given the deck the other players' goal cards
are multivariate hypergeometric over their hand sizes. Summing over those splits
gives the expected payout, the bonus share included. Holding ten spades makes
clubs the goal with probability 198/204: 66 ways to hold ten of twelve spades,
times three decks with spades long, against one way for each of the six decks
where spades has ten cards.

```
$ cfr-solver figgie-hand S5C2H2D1
expected payout 43.66 (ante 50)

suit     held   goal      buy     sell
S           5  0.185     1.90     3.96
C           2  0.494    24.85     5.64
H           2  0.135     7.62     1.63
D           1  0.185     2.27     1.87
```

A third club is worth $24.85 to this hand while clubs are the goal only half the
time: most of that is the bonus, since two clubs rarely win it and three often
do. Buying or selling conditions on the card existing (an eleventh spade proves
spades is the long suit, which makes it worthless), so the buy and sell
columns are not mirror images.

Five bots play it. `passive` never trades. `noise` is a zero-intelligence
trader in the sense of Gode and Sunder: a random limit price from 1 to 15, and
it only trades at prices inside it. `fundamentalist` values each suit by the
exact change in expected payout from one more or one less card, takes any quote
better than that, and otherwise quotes `edge` dollars away from it. `counter`
does the same but also counts cards: every sale by a player not known to hold
that suit proves another card exists, and the posterior is conditioned on those
lower bounds. `bottom-feeder` follows DiSilvio, Luo and Ozerov's agent of that
name: it values a suit at the average traded price (or the mid) and pennies the
book.

```
$ cfr-solver figgie --games 3000
3000 games of 200 ticks, seats shuffled, 9.93s
bot                mean pnl   stderr
fundamentalist       +15.15     1.08
counter              +17.90     1.08
bottom-feeder        +14.21     0.96
noise                -47.26     0.98
```

The informed bots split what the noise trader loses. Two counters against two
fundamentalists come out +1.3 and +0.8 against -0.8 and -1.4 per game (3,000
games, standard errors 0.95), so counting cards is worth a little and not much
at this table. A passive player at a table of three counters loses $20.69 a
game: the others pile up the goal suit between them and take the bonus. Four
bots that only take and never quote do not trade at all.

![Counter's profit against its quote edge](docs/figgie-edge.svg)

The sweep above widens the counter's quotes against a fundamentalist, a
bottom-feeder and a noise trader. At an edge of 0 it makes $5.81 a game and the
fundamentalist $22.94; by an edge of 20 it makes $31.28 and the fundamentalist
$3.42. Edges of 40 and 1000 make +31.9 over 3,000 games, so the curve has
flattened by 20.
Quoting at its own value just hands the fundamentalist free options. The
counter does best by never posting a quote anyone would hit and only taking
other people's mistakes, which here means the fundamentalist's quotes, since
the fundamentalist still quotes $2 from a value computed without counting.

```
$ cfr-solver figgie-edge --edges 20 --games 1500 --svg docs/figgie-edge.svg
```

### Solving an abstracted Figgie

The full game is far too big for a tree: 40 cards dealt four ways, then
hundreds of actions per player with prices from 1 to whatever a player can
pay. `Figgie_abs` makes a game the solver can handle while keeping the real
engine underneath, so payoffs, quotes, trades and the book clearing after
every trade are the actual rules. The training game is a few rounds; in each
round every player acts once in a random order (a chance node), and at the end
everyone is paid by `Figgie.pnl`.

What a player sees is cut down to a short key. Its beliefs come from the
counter's card counting: the posterior over the 12 decks given the dealt hand
and the cards other players have been seen to sell. From that it takes the
most likely goal suit and keeps only the round, how sure it is (goal
probability under 0.5, 0.75, 0.95 or above), how many of that suit it holds
(capped at 5), the best bid in that suit (none, its own, someone else's under
what its card is worth, or at or above it), the best offer the same way
against what one more card is worth, and whether some other suit it holds has
a bid above that card's value. Which suit it is and which seat it sits in are
dropped, since the game is symmetric in both. The actions are pass, bid at 0.6
or 0.9 of the value of one more card, offer at 1.1 or 1.4 of the value of one
card less, lift the offer, hit the bid, and dump a card of another suit into
the richest such bid. Values are the exact ones from `Figgie`, and a test
checks that the key alone fixes which actions exist.

The solver is external sampling on `Lazy_mccfr`, the hash-table sampler from
the multiplayer section, since there is no tree to build. Two things measure
the result. First an abstract best response: seat 0 learns alone (same
sampler, the other three seats fixed to the profile) and its gain is measured
on 40,000 deals played both ways, the same deal for each side, which takes out
most of the luck of the cards. Then the trained profile plays the bots from
the section above, from the same seat and on the same deals as the other
candidates.

```
$ cfr-solver figgie-cfr --pace clock -n 20000 --br 20000 --playouts 40000 --games 4000 --top 8
figgie-4p-3r: external-sampling MCCFR, 20000 iterations

 iteration  infosets        nodes   seconds
         1       121         2065       0.0
       100       474       218782       1.0
      1000       630      2222955      10.9
     10000       735     22150930      70.1
     20000       765     44308959     125.8

seat 0 against 3 copies of a fixed profile, 40000 paired deals
profile              itself    best response             gain
uniform        +0.09 +- 0.25     +8.24 +- 0.26     +8.15 +- 0.15
mccfr          +0.07 +- 0.25     -0.36 +- 0.25     -0.42 +- 0.05

one seat in a field of fundamentalist, counter, bottom-feeder, 4000 games of 3 ticks
bot                mean pnl   stderr
mccfr                 +5.44     0.88
abstract-uniform      -0.98     0.83
fundamentalist        +3.37     0.84
counter               +3.37     0.84
passive               -3.39     0.76

most visited infosets (round, confidence, held, bid, offer, junk)
204000  pass 0.00 bid-lo 1.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00
202000  pass 0.01 bid-lo 0.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.99
203000  pass 0.00 bid-lo 1.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00
201000  pass 0.01 bid-lo 0.99 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00
202001  pass 0.00 bid-lo 0.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00 dump 1.00
204001  pass 0.00 bid-lo 0.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00 dump 1.00
203001  pass 0.00 bid-lo 0.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00 dump 1.00
201001  pass 0.00 bid-lo 0.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00 dump 0.99
```

(The checkpoint table above is cut to five rows.) Against a uniform profile
over the same abstract actions a best response finds $8.15 a game. Against
the MCCFR profile, 20,000 iterations of the same learner find nothing: its
average does $0.42 worse than the profile itself. That is a lower bound on the
abstract exploitability, not the exploitability, but it is the number that
went from clearly positive to zero. The strategy it settled on in the last
round is easy to read: bid low (60% of value) with three or more of the
suspected goal suit, offer high with exactly two, and always dump junk into a
rich bid. In three-tick games against the bots it makes $5.44 a game where the
fundamentalist makes $3.37 from the same seat on the same deals.

Real Figgie is long, and that is where the abstraction breaks. In 200-tick
games the first version acted at every tick with the round taken from the
clock, and it lost $59.70 a game: a strategy trained for three decisions was
making two hundred. Acting once per round, at evenly spaced ticks, it loses
$7.77, ahead of passive (-$16.18) and the uniform abstract bot (-$15.26) but
behind the fundamentalist (+$2.38), which trades every tick.

### Long games

`--pace events` (now the default) changes what a round is. The engine counts
public events: a trade, or a quote that rests (a quote that does not beat the
book is rejected, so a resting one is always a new best). In the training game
a round still deals the seats a random order, but it ends at the first event,
and a round in which every player passes ends the game, since nothing will
change after that. After the last counted event every player gets one closing
turn in which only taking is allowed (pass, lift, hit, dump). Without it a
quote posted on the last event was worth nothing because the game stopped
before anyone could take it, the last round's strategy came out uniform over
the quoting actions, and that is the strategy the bot then used for most of a
real game. The first event-paced run, before the closing turn existed, lost
$65.20 a game.

In a real game the bot keeps the event count it last acted at. When the count
has not moved it passes, and when it has, it acts once with the round set to
the count (capped at the last trained round). That is the same thing a seat
sees in the training game: one chance to act between events, and a new chance
after every event, including its own.

Self-play still loses. Six event rounds with 20,000 iterations give a profile
an abstract best response cannot beat (-0.89 +- 0.13), and it loses $22.18 a
game in the 200-tick field. The profile is close to an equilibrium of the
abstract game against copies of itself, and copies of itself are not what it
meets: the bots act every tick, price every suit, take anything 0.5 better
than their own value, and the counter reads trades the same way the
abstraction does.

`--field` trains against the field instead. `Figgie_abs.Against` puts the rule
bots in seats 1 to 3 of the training game as chance nodes: at a bot's turn a
fresh copy of it is built from its dealt hand and the public trades and asked
for a move. That is the same decision rule as the long-lived bot, whose only
memory is the card tally. Only seat 0 has decisions, so this is a best
response inside the abstraction to the actual opponents. Building the bots on
every visit made the values (posterior, buy and sell value of every suit) the
cost, and a table keyed by the hand, the seen cards and the other hand sizes
cut 2 million nodes from 52.2 s to 4.6 s with the same strategy.

With only one learner the tree is narrow, so the cost is the learner's own
branching: seven actions at up to six decisions. `--sampling average` is
average strategy sampling (Gibson, Burch, Lanctot and Szafron 2012): the
traverser tries action a with probability max(epsilon, (beta + tau s(a)) /
(beta + sum s)), where s is the strategy sum, and divides what it gets back by
that probability, so the counterfactual values stay unbiased and actions the
average has given up on are mostly skipped. With epsilon 0.05, tau 100 and
beta 100 it ran 1.05M iterations of the four-round field game in 1e8 nodes
against 287,039 trying every action. On two-player Leduc, where infosets have
two or three actions, it buys almost nothing (247,718 iterations against
223,146 in 1e7 nodes), which is what the paper predicts.

```
$ cfr-solver figgie-cfr --field --sampling average --rounds 6 -n 150000 --games 4000 --ticks 200 --top 8
figgie-4p-6e-field: external-sampling MCCFR with average strategy sampling, 150000 iterations

 iteration  infosets        nodes   seconds
         1        28          592       0.0
       100       536       228344       0.6
      1000       955      2103334       4.5
     10000      1424     16508189      23.5
    100000      1623     77592937      87.9
    150000      1651    101850950     112.1

one seat in a field of fundamentalist, counter, bottom-feeder, 4000 games of 200 ticks
bot                mean pnl   stderr
mccfr                 +8.79     0.81
abstract-uniform     -61.28     1.04
fundamentalist        +2.38     0.86
counter               +2.67     0.86
passive              -16.18     0.56

most visited infosets (round, confidence, held, bid, offer, junk)
604000  pass 1.00
002000  pass 0.00 bid-lo 1.00 bid-hi 0.00 offer-lo 0.00 offer-hi 0.00
003000  pass 0.07 bid-lo 0.90 bid-hi 0.00 offer-lo 0.04 offer-hi 0.00
601000  pass 1.00
603000  pass 1.00
600000  pass 1.00
001000  pass 0.52 bid-lo 0.00 bid-hi 0.35 offer-lo 0.00 offer-hi 0.12
605000  pass 1.00
```

(Checkpoints cut to six rows.) Same deals and seats as the runs above, so the
baselines repeat to the cent: the bot makes $8.79 a game where the
fundamentalist makes $2.38. It is an exploiter, trained on these opponents,
and it says nothing about how it would do against anyone else. What it
learned is mostly patience: with no read on the goal suit and two or three of
the favourite it bids at 60% of value and nothing else, and with one it passes
about half the time.

Five players, with a noise trader added to the field, is a richer market for
everyone informed:

```
$ cfr-solver figgie-cfr --players 5 --field --sampling average --rounds 6 -n 100000 --games 4000 --ticks 200
one seat in a field of fundamentalist, counter, bottom-feeder, noise, 4000 games of 200 ticks
bot                mean pnl   stderr
mccfr                 +9.23     0.76
abstract-uniform     -91.72     0.95
fundamentalist        +9.42     0.82
counter              +10.17     0.82
passive              -15.17     0.45
```

There the field-trained bot is level with the fundamentalist and behind the
counter. A likely reason is that the noise trader quotes every suit at random
prices, while the abstraction only trades the suspected goal suit and dumps
into bids on the others, so the cheap offers in the other three suits go to
the bots.

### A local best response with the real action set

The abstract best response above plays with the abstract actions and reads
the same short key, so it can only find holes the abstraction can express.
`Figgie_lbr` checks the profile from outside. It is a local best response in
the sense of Lisý and Bowling (2017), who used it to show that the abstraction
poker bots of the time were far more exploitable than anyone had measured. At
each of its turns seat 0 lists every move the engine would accept on a price
grid: pass, lift or hit any quote, and a resting bid or offer in any suit at
1 to 8, 10 to 20 in steps of two, 23, 26 and 30, plus one tick inside the
current best quote. It scores each one and plays the best. The other seats
play the profile throughout. The training game's protocol stays (rounds end
at an event, a closing take-only turn), so this is a lower bound on how much a
deviation gains in that game with no limit on prices or suits.

Scoring needs the hidden hands. Seat 0 draws a deck from its posterior given
its own hand, deals the remaining cards at random, and discards deals in
which some player sold a card it never had or has an offer resting without a
card behind it. Each surviving deal is weighted by the probability the
profile gives to every move the other seats actually made, recomputed from the
sampled hands. That weight carries real information: abstract prices are
fractions of the value of one more card, so a bid at 7 rules out most hands. 16
deals are resampled by weight from 256 proposals (up to four batches of 256 if
none explains the moves, then the consistent deals unweighted; the output
counts those decisions). Every candidate is rolled out on the same 16 deals
with the same seeds, so the comparison between two moves is far less noisy
than either value. After its move seat 0 assumes it passes to the end, the
counterpart of LBR's check/call; `--continuation profile` plays the profile
instead (against the full abstraction below it finds $0.84 against $1.13
passive, within noise of each other).

```
$ cfr-solver figgie-cfr -n 20000 --br 20000 --playouts 40000 --games 4000 --ticks 3 --top 6 --lbr 6000
seat 0 against 3 copies of a fixed profile, 40000 paired deals
profile              itself    best response             gain
uniform        +0.01 +- 0.25     +3.34 +- 0.26     +3.33 +- 0.10
mccfr          -0.09 +- 0.25     -0.23 +- 0.25     -0.15 +- 0.04

local best response at seat 0 (16 samples of 256 proposals, passive continuation), 6000 games
profile              itself              lbr             gain   pass  quote   take  seconds
uniform        +0.29 +- 0.65     +6.73 +- 0.68     +6.43 +- 0.35  37.5%  44.1%  18.4%    109.6
  775 of 12499 decisions had no proposal the profile could explain
mccfr          -0.35 +- 0.64     +2.23 +- 0.66     +2.58 +- 0.32  45.7%  42.7%  11.6%    101.7
  301 of 11081 decisions had no proposal the profile could explain
```

(Training checkpoints, the field games and the infoset list cut.) Three event
rounds, 20,000 iterations. The abstract best response, after 20,000
iterations of its own, finds nothing against the MCCFR profile (-0.15). The
local best response takes $2.58 a game from it on the same game, about eight
standard errors, quoting on 43% of its turns and taking on 12%. Each game is paired: the deal and the other seats'
random draws are the same for the profile and for the local best response
until the first move where they differ. Seconds are wall time on 16 domains.

### Searching the abstraction

`--abs` picks the abstraction. `fine` has eight confidence buckets instead of
four (cuts at 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 and 0.97) and adds the value of one
more card of the goal suit in bands of $4 (over 4,000 four-player deals the
value at the start runs from under $4 to over $40, with most hands between 4
and 8, 16 and 20, or 24 and 28). `book` keeps the key but quotes relative
to the book: one tick inside the best quote, or halfway between it and the
card's value, and falls back to the fixed fractions when that side is empty.
`scoop` adds a buy of another suit offered below what one more card of it is
worth, the mirror of the dump, with a flag in the key. `full` is all three.
The key length tells them apart, and the round is one base-36 character, so
the key works up to 34 rounds. Each was trained and checked as above, with the
same seeds:

| abstraction | infosets | abstract BR gain | LBR gain | field, 3 ticks |
|-------------|---------:|-----------------:|---------:|---------------:|
| coarse      |      580 |     -0.15 ± 0.04 | +2.58 ± 0.32 | +5.01 ± 0.88 |
| fine        |    1,523 |     -0.30 ± 0.06 | +3.41 ± 0.34 | +4.31 ± 0.87 |
| book        |      599 |     -0.14 ± 0.04 | +2.48 ± 0.33 | +4.86 ± 0.88 |
| scoop       |      803 |     -0.35 ± 0.06 | +2.16 ± 0.34 | +4.34 ± 0.87 |
| full        |    2,005 |     -0.65 ± 0.07 | +1.13 ± 0.31 | +4.60 ± 0.88 |

The abstract best response cannot tell these apart; all five look like
equilibria from inside. The local best response can. Finer beliefs alone made
the profile more exploitable at this budget: two and a half times the
infosets for the same 20,000 iterations. Book-relative quotes alone changed
nothing measurable. Scooping helped a little, and all three together cut the
gain to $1.13, less than half of coarse. The field column (one seat against
the fundamentalist, counter and bottom-feeder, same deals) does not follow
the same order: coarse still makes the most. Being hard to exploit and making
money from three particular rule bots are different targets.

The same idea on the five-player field-trained bot, where the noise trader
quotes every suit at random prices, did not pay off. Trained exactly as in the
five-player run above (six event rounds, 100,000 iterations of average
strategy sampling, then 4,000 games of 200 ticks):

| abstraction | infosets | mean pnl     |
|-------------|---------:|-------------:|
| coarse      |    1,278 | +9.23 ± 0.76 |
| scoop       |    2,073 | +9.04 ± 0.84 |
| full        |    4,892 | -6.44 ± 0.95 |

The coarse run reproduces the earlier number to the cent. Scooping costs
nothing and gains nothing, and the full abstraction loses $6.44 a game. I do
not know why yet. It has 3.8 times the infosets of coarse for the same
iterations, and its book-relative quotes were never tried against bots that
act at every tick. Training past nine event
rounds now works (the key no longer collides at round 10), but it is not
cheap: the five-player field game with 12 event rounds touched 421 million
nodes in its first 1,000 iterations (487 s), where six rounds need 97 million
for all 100,000.

## Exploiting an opponent

An equilibrium never loses to anyone, but it also leaves most of a weak
player's mistakes on the table. A best response to a model of the opponent
takes everything the model offers and can lose badly if the model is wrong or
the opponent changes. Three modules sit between the two.

`Model` counts the opponent's actions at each information set from observed
hands, with both players' cards shown afterwards as in Johanson and Bowling
(2009), and turns the counts into a strategy: frequencies where something was
seen, uniform where nothing was, or with a Dirichlet prior added to every count.

`Restricted` builds new games out of an existing one. The restricted Nash
response (Johanson, Zinkevich and Bowling 2007) puts a coin at the root: with
probability p the opponent is pinned to the model for the whole hand (their
decisions become chance nodes with the model's probabilities), otherwise they
play freely. The exploiter never sees the coin, so both branches share the
exploiter's information sets. Solving that game gives a strategy that maximizes

```
p u(s, model) + (1 - p) min_t u(s, t)
```

so for each p it is the best trade between what it wins against the model and
what it can lose to anyone. The data-biased response (Johanson and Bowling 2009)
moves the coin to every opponent information set, with a probability that grows
with the number of times that set was observed: 1-step, 10-step, 0-10 linear or
the s-curve n / (s + n), each scaled by Pmax. Sets that were never observed get
0, so the opponent plays freely there and the model needs no default policy.
Both are plain `Game.S` modules, so CFR, the best response and the exact LP run
on them unchanged.

![Worst-case loss against gain for counter-strategies in Leduc hold'em](docs/exploit-leduc.svg)

The opponent here plays half equilibrium, half "always raise" at every
information set. We watch it for 1000 hands while playing uniformly at random,
which reaches 120 of its 144 information sets, and solve each counter-strategy
with 2000 CFR+ iterations. Both axes are per hand, measured exactly against the
real opponent and its best response (selected rows):

```
$ cfr-solver frontier --opponent loose --hands 1000 --svg docs/exploit-leduc.svg
method           p       loss       gain
rnr-truth     0.90     0.5455     1.2004
rnr-model     0.50     0.2796     0.8486
rnr-model     0.90     1.8481     0.7738
rnr-model     1.00     2.8486     0.6071
dbr-model     0.90     0.6518     1.0758
rnr-truth     1.00     1.4143     1.2141
```

Knowing the real strategy, p = 0.9 keeps 1.200 of the 1.214 a best response
gains and risks 0.546 instead of 1.414. With the estimated model, the
restricted Nash response peaks at p = 0.5 and then gets worse in both
directions: at p = 1 it wins half as much and can lose 2.85 a hand, because it
trusts a frequency from two observations as much as one from two hundred. The
data-biased response at Pmax = 0.9 wins 1.076 for 0.652. This is the main result
of the 2009 paper, reproduced on a much smaller game.

`Safe` plays sessions of repeated hands, refits the model every 100 hands and
measures everything exactly: after each hand it adds u(s_t, t_t) - v to a
running margin, where v is the guaranteed value of our CFR equilibrium (its own
worst case, so the equilibrium never goes below 0). The opponent below plays
uniformly for 300 hands as bait, then plays an exact best response to whatever
strategy we use on each hand, which is the worst adaptive opponent there is.
The budget policies follow Ganzfried and Sandholm's "risk what you've won":
keep a budget k of winnings above v and play the most exploitative restricted
Nash response (largest p on a grid) whose worst-case loss fits in k. With the
expected update, k grows by u(s_t, t_t) - v, which is at least k minus the loss
we allowed, so k never goes negative against any opponent. With the realized
update, a lucky run of cards grows k without any gift from the opponent, and
the policy then risks money it never won.

```
$ cfr-solver safety -g leduc --seeds 10
leduc, 3000 hands, bait for 300 then a best response to our current strategy, 10 seeds
policy                 expected   realized  worst low  low < 0  exploit
equilibrium              203.11     125.71       0.00        0       0%
best response          -3983.69   -4054.39   -4319.30       10      97%
rnr p=0.5                 64.07      17.91     -12.49        1      97%
rnr p=0.9              -1473.81   -1531.59   -1943.61       10      97%
dbr 0-10 linear 0.9     -301.34    -352.09    -388.47       10      97%
budget realized         -124.84    -182.59    -340.49        8      13%
budget expected            0.02    -109.49       0.00        0      11%
```

"expected" and "realized" are the session's margin above 3000 v (exact and
sampled), "worst low" the lowest running exact margin over all seeds, and
"exploit" the share of hands not played with the equilibrium. Only the
equilibrium and the expected budget stay above 0 in every session. Against
this opponent the budget gives back everything it won and finishes at 0, while
the equilibrium keeps its 203: safety against a perfect adapter costs the
winnings. Against a fixed opponent nothing is given back. In Kuhn with the bait
kept for the whole session (`--after 3000`, 20 seeds), the expected budget makes
1581 against 556 for the equilibrium, the same as a best response, and with the
switch at 300 it again ends at exactly 0 with no seed below it, while realized
budgets go negative in 12 of 20.

### Populations of best responses

`Psro` is policy-space response oracles (Lanctot et al. 2017) for any number
of players. Each player keeps a population of strategies, starting from "first
action everywhere". The meta-game is the tensor of expected values between
every combination of members, a meta-solver picks a mixture over each
population, and every player adds a response to the others' mixtures. With a
Nash meta-solver and exact best responses this is the double oracle method
(McMahan, Gordon and Blum 2003); with uniform weights it is fictitious play
over the population.

Mixing strategies in an extensive-form game is not the same as averaging their
probabilities at each information set. `Psro.mixture` weights each strategy by
its own reach of the information set, so the result plays exactly like picking
one strategy at random at the start of the hand. A test checks that the value
of the mixture equals the weighted sum of values, to 1e-12, for random mixed
strategies in Leduc.

#### A warm-started meta LP

Double oracle adds one row and one column to the meta-game per iteration.
Solving the new LP from scratch made the meta-solver almost the whole cost:
0.05 ms per payoff entry and per best response, 1.2 s for one cold LP on a
random 160x160 game. `Meta_lp` keeps a simplex tableau alive across iterations.
It solves the column player's problem, max sum(y) subject to (A + c) y <= 1 and
y >= 0, with the shift c making every entry positive, so the game value is
1/z - c and the row player's mixture comes out of the dual prices of the slack
columns for free. That LP is cheap to grow in both directions:

- A new column is a new variable. The old basis stays primal feasible, its
  tableau column is B^-1 a, read off the slack columns that hold B^-1, and a
  few primal simplex pivots restore optimality.
- A new row is a new constraint. Its slack enters the basis and the old basis
  stays dual feasible, so the dual simplex repairs the one infeasible row.

The tableau is generic over the field, so the same code runs in exact
rationals and in floats. Floats needed real work. Double oracle matrices are
very degenerate, and past about 340 strategies the first version started
reporting optimal tableaus whose mixtures were 0.03 from an equilibrium of the
restricted game. Three changes fixed it. Entries that the tolerance calls zero
are still divided and eliminated (the first version skipped them and left
them stale). The ratio test is Harris's two-pass rule: relax every bound by
1e-9, then take the largest pivot within that step. And after every solve the
normalized mixtures are checked against the stored matrix; if the restricted
game's duality gap is above 1e-10, the tableau is rebuilt from the original
matrix with the same basis, the way revised simplex codes reinvert. On the
full Leduc run that rebuild happens twice.

```
$ cfr-solver psro -g leduc --iterations 403 --meta nash,uniform --svg docs/psro-leduc.svg
nash        403 iterations, populations 403/404, value -0.085606, NashConv 5.88e-11, 20.4s
uniform     403 iterations, populations 404/404, value -0.140735, NashConv 0.348, 5.1s
```

Fictitious play never stops on its own, so the run is capped at 403. Double
oracle stops there by itself, and it stops at the same place with a cap of 3000.

![NashConv of double oracle and fictitious play in Leduc](docs/psro-leduc.svg)

The same 160 iterations that took 95.3 s with a cold LP per iteration now take
1.1 s, and double oracle runs to the end: after 403 iterations no best
response is new, the value is -0.085606424 (the exact sequence-form LP gives
-0.085606424) and NashConv is 6e-11.

#### Other meta-solvers and approximate oracles

`Meta_game` holds the meta-game tensor and two more solvers. Projected
replicator dynamics (PRD, from the PSRO paper) runs discrete replicator steps
on every population at once, projects each mixture back onto the simplex with
a floor of gamma/K per strategy, and returns the average over the trajectory
(10,000 steps of dt = 0.001, gamma = 1e-6). Alpha-rank (Omidshafiei et al.
2019) builds a Markov chain over pure profiles in which one population at a
time is invaded by a mutant, with fixation probability
(1 - e^(-alpha d)) / (1 - e^(-m alpha d)) for a payoff gain d, and uses the
marginals of its stationary distribution (alpha = 100, m = 50 here). The
fixation probability goes through `expm1` with a factored form for losses, so
alpha = 10^4 underflows to 0 instead of giving NaN. The stationary
distribution is a dense linear solve, which limits alpha-rank to a few
thousand profiles.

`Cfr_br` is an approximate oracle: k iterations of CFR+ for one player while
the others are frozen, returning the linearly weighted average. Its output is
mixed, so populations can hold mixed strategies, and the reach-weighted
mixing above handles that.

On Leduc after 50 iterations the alpha-rank and PRD mixtures are at NashConv
0.467 and 0.552, Nash at 1.18 and uniform at 2.12, so early on the softer
meta-solvers lead (docs/psro-meta-leduc.svg). Approximate responses help more
than a different meta-solver:

```
$ cfr-solver psro -g leduc --iterations 150 --meta nash --oracle best,cfr:10,cfr:100,cfr:1000
nash best        150 iterations, populations 150/151, value -0.076189, NashConv 0.129, 1.0s
nash cfr:10      150 iterations, populations 151/151, value -0.085071, NashConv 0.0882, 1.3s
nash cfr:100     150 iterations, populations 151/151, value -0.087379, NashConv 0.0519, 2.8s
nash cfr:1000    150 iterations, populations 151/151, value -0.085850, NashConv 0.0518, 16.9s
```

![NashConv by oracle in Leduc](docs/psro-oracle-leduc.svg)

A pure best response adds one corner of the strategy space per iteration. A
CFR+ average after 100 iterations is already mixed wherever the opponent's
mixture leaves several actions close in value, so each new member covers more
of the equilibrium's support. Going from 100 to 1000 CFR+ iterations buys
nothing.

Three-player Kuhn has no LP meta-solver (the code refuses one for games that
are not two-player zero-sum), so it runs PRD, alpha-rank and uniform. PRD with
exact best responses stops after 10 iterations at NashConv 0.192: PRD's
mixture is not a Nash equilibrium of the meta-game, every best response to it
is already in the population, and nothing new gets added. With the CFR+ oracle
it keeps going, to 0.084 at 30 iterations. Alpha-rank reaches 0.214 (best) and
0.139 (CFR+) in 10 iterations, where its chain already has 1331 states.
Full-tree DCFR gets three-player Kuhn to 6e-10, so populations are not how to
solve a game this small; the comparison between meta-solvers is the point.

![NashConv of PSRO in three-player Kuhn](docs/psro-kuhn3.svg)

## Local best response

An exact best response needs the whole tree, which stops being possible long
before the games people care about. Lisy and Bowling (2017) bound
exploitability from below with a local best response (LBR): at each of its
decisions, LBR keeps a belief over the opponent's private states (Bayes on the
opponent's strategy), values each action by assuming play continues with a
fixed rollout policy (check/call to showdown in their poker version), and takes
the best one. Whatever LBR plays is a real strategy, so its value against the
target can never exceed the best response's.

`Lbr` runs this on the flat game tree for any number of players. One pass
accumulates, for every infoset of the responder, the belief-weighted value of
each action (chance and opponent reach times the value of the subtree under the
rollout), the argmax becomes a pure strategy, and a second pass scores it
exactly. Three rollouts are built in: the target's own strategy for the
responder (LBR is then one step of policy improvement), uniform, and "prefer
this action" (`c` for check/call in Leduc). The tree version is not the point
of LBR (it takes about half the time of the exact best response here: 20 ms
against 59 ms in Liar's dice), but it allows measuring how tight the bound is:

```
$ dune exec cfr-solver -- lbr -g leduc -n 10000 --svg docs/lbr-leduc.svg
leduc: NashConv of the CFR+ average, exact and by local best response

iteration       exact        lbr own    lbr uniform   lbr prefer:c
        1   4.747e+00      4.400e+00      4.400e+00      3.928e+00
       10   1.221e+00      1.109e+00      3.412e-01      7.114e-01
      100   2.683e-02      2.515e-02     -4.347e-02     -1.250e-02
     1000   5.045e-04      4.228e-04     -5.096e-02     -4.162e-02
    10000   1.083e-05      9.723e-06     -5.017e-02     -4.206e-02
```

![Exact and local best response along a CFR+ run in Leduc](docs/lbr-leduc.svg)

With its own strategy as the rollout, LBR finds 74% to 96% of the exact
NashConv in Leduc all the way down to 1e-5, and 91% to 99% in Liar's dice from
10 iterations on. The fixed rollouts are only useful far from equilibrium:
once the target is decent, LBR with a uniform or check/call continuation loses
to it, and the "bound" goes negative (-0.05 in Leduc, -0.09 in 5-card
Goofspiel). Lisy and Bowling report the same failure in no-limit hold'em: against a bot
whose full best response wins about 90 mbb/hand, LBR scored -536. Goofspiel is
the loosest case for the own rollout, between 35% and 79% of the exact value
after 20 iterations, probably because each player makes four bids and a
one-step lookahead misses deviations that only pay off over several turns.

## Deep CFR

Everything above stores one regret per infoset and action. Deep CFR (Brown,
Lerer, Gross and Sandholm 2019) replaces that table with a neural network, so
that infosets which look alike share what they learn and the game never has to
be enumerated. This repo has no ML dependency, so the network is written from
scratch: `Autodiff` is a reverse-mode tape over matrices (matmul, bias, ReLU, a
masked weighted MSE and a masked softmax cross-entropy), `Mlp` stacks it into a
ReLU network with Adam and gradient clipping, and every gradient is checked
against central finite differences in the tests.

One iteration of `Deep_cfr`, for each player in turn:

1. Run K external-sampling traversals with the current policies. At the
   traverser's decisions every action is explored and the sampled regrets
   (each action's value minus the policy's value) go into that player's
   advantage memory, tagged with the iteration t. At the opponent's decisions
   one action is sampled and the opponent's policy goes into its strategy
   memory.
2. Train a fresh network on the advantage memory with loss weighted by t, which
   is what Linear CFR's weighting looks like for a regressor. Regret matching
   on its outputs is the next policy, with all the mass on the largest
   advantage when none is positive, as in the paper.

Both memories are reservoir samples, so every sample ever produced has the
same chance of being kept. After the last iteration a strategy network is
trained on the strategy memory, and that network is Deep CFR's answer.

Steinberger (2019) pointed out that the strategy network adds a second
approximation for no reason: the average strategy is already determined by
the sequence of advantage networks, weighted by t and by the player's own
reach. In a game the size of Leduc that average can be computed exactly at
every iteration from the policies, which gives the SD-CFR curve below. A third
curve keeps the same memories and the same sampling but replaces each network
by the exact weighted mean of its targets per infoset, which is what a perfect
regressor would output. The gap between that curve and the networks is the
cost of the function approximation alone.

Infosets are encoded from their keys: one-hot private card, one-hot board
card, and four slots per betting round with a call bit and a raise bit (22
inputs for standard Leduc, 7 for Kuhn). The tests check the encoding is
injective over all 936 Leduc infosets.

```
$ dune exec cfr-solver -- deep -g leduc -n 100 -k 1000 --domains 8 --svg docs/deep-leduc.svg
iteration  traversals     current      sd-cfr         net       exact     tabular  seconds
        1        1000   1.902e+00   2.374e+00   2.460e+00   2.374e+00   6.407e-01      4.1
       10       10000   1.069e+00   5.306e-01   5.822e-01   6.419e-01   1.255e-01     44.6
       20       20000   8.815e-01   3.087e-01   3.083e-01   2.544e-01   9.681e-02     89.7
       50       50000   1.756e+00   2.303e-01   2.386e-01   1.290e-01   6.262e-02    257.8
      100      100000   2.781e+00   1.386e-01   1.855e-01   6.284e-02   3.911e-02    468.0
```

![Deep CFR on Leduc against exact memories and tabular external sampling](docs/deep-leduc.svg)

Exploitability is half the NashConv, in chips per hand. With a 64x64 network trained for 2,000
Adam steps of 256 samples per iteration, SD-CFR gets to 0.139 after 100,000
traversals per player and the strategy network to 0.186. The same memories
with exact means reach 0.063, so at this budget the network costs a factor of
2.2, and the gap widens as the run goes on: the memory grows to 870,000
samples, but each fresh network still sees 512,000 draws. Tabular external
sampling with linear weighting, which updates its regrets after every
traversal instead of once per 1,000, is at 0.039. The current policy never
settles (0.88 to 2.8), which is normal for CFR: only the average carries the
guarantee. SD-CFR is ahead of the strategy network at 50 and 100 iterations,
as Steinberger reports, but that is not a rule: on Kuhn below the strategy
network finished ahead.

The training budget mattered more than anything else. At 50 iterations, 300
steps of 256 gave SD-CFR 0.475, 1,000 steps of 512 gave 0.236 and 2,000 steps
of 256 with a learning rate of 3e-3 gave 0.179. On Kuhn (`-g kuhn -n 100 -k
100 --hidden 32 --steps 300 --batch 64`) a single hidden layer of 32 reaches
0.028 for SD-CFR, 0.018 for the strategy network and 0.0095 with exact
memories.

### Training on several domains

Each batch is split across OCaml 5 domains. Every domain has a replica of the
network that shares the weights but owns its gradient buffers, draws its own
rows from the memory with its own generator, and runs forward and backward on
its tape. A spinning barrier then lets domain 0 add the replicas' gradients,
each scaled by its share of the batch weight, and take the Adam step. The
first version barely scaled, and the reason was allocation: `Array.iteri`
over a float array boxes every element, which came to 360,000 words per step,
and the per-op result arrays went to the shared major heap. Plain loops and a
tape arena that hands back the same buffers each step cut allocation by a
factor of 20. Ten Leduc iterations with 300 steps per network went from 17.2 s
on one domain to 6.5 s on four, with nothing more to gain past that on this
machine (16 logical cores). Results depend on the number of domains (each one draws its own rows),
but not on timing.

### Faster kernels and bigger batches

Nearly all of a training step is the three matmuls of each layer (forward,
input gradient, weight gradient), and ocamlopt does not vectorize, so the
gains have to come from memory traffic and dependency chains. The forward
pass gathers the nonzero entries of each input row (after a ReLU about half
are zero) and adds four scaled weight rows per pass over the output row, so
each output element is loaded and stored once per four multiply-adds instead
of once per one. The weight gradient does the same with four rows of the
output gradient, and the input gradient runs four dot products at once with
separate accumulators, which breaks the chain of dependent additions. The
first version passed the four multipliers to the inner function as
arguments, and ocamlopt boxes float arguments of a function it does not
inline: allocation went from 1,246 to 94,083 words per step. Loading them
inside the kernel fixed that. `bench mlp`, one Adam step, old and new back
to back:

| batch | layers | before | after | Gflop/s after |
|------:|--------|-------:|------:|--------------:|
| 256 | 30x64x64x3 | 3.15 ms | 2.10 ms | 4.5 |
| 1,024 | 30x128x128x3 | 36.8 ms | 22.9 ms | 5.5 |
| 2,048 | 64x256x256x256x8 | 446 ms | 260 ms | 7.1 |

Ten Leduc iterations of the run above went from 33.2 s to 24.6 s with the
same exploitability to four digits.

That made a run with the training budget of the SD-CFR and DREAM papers on
Leduc (3,000 batches of 2,048 per network, 12 times the compute of the
default) affordable:

```
$ cfr-solver deep -g leduc -n 100 -k 1000 --domains 12 --steps 3000 --batch 2048
iteration  traversals     current      sd-cfr         net       exact     tabular  seconds
       10       10000   9.585e-01   6.523e-01   5.361e-01   6.419e-01   1.255e-01    152.2
       20       20000   1.306e+00   2.454e-01   2.676e-01   2.544e-01   9.681e-02    312.8
       50       50000   8.862e-01   1.755e-01   1.895e-01   1.290e-01   6.262e-02    706.7
      100      100000   1.396e+00   1.042e-01   1.139e-01   6.284e-02   3.911e-02   1338.5
```

At 100 iterations SD-CFR goes from 0.139 to 0.104 and the strategy network
from 0.186 to 0.114. The exact-memory curve is the same as before (same
memories, no network), so the cost of the function approximation drops from
a factor of 2.2 to 1.7. The gap still widens from 20 iterations on, where
the networks are as good as exact means. My guess is network capacity
(64x64) rather than training steps, but I have not run that test yet.

## Tuning discounted CFR

DCFR has three knobs: alpha discounts positive regrets, beta negative ones,
and gamma weights the average. `cfr-solver landscape -g GAME -n N` runs every
combination of alpha in {0.5, 1, 1.5, 2, 2.5, 3, 4, inf} and gamma in
{0, ..., 6} for beta = -inf (DCFR+), beta = 0 and beta = 1, plus PDCFR+ over
the same (alpha, gamma) grid, 229 runs in all, spread over OCaml domains.

![Discounting grid on Leduc](docs/landscape-leduc.svg)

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
are [docs/landscape-kuhn.svg](docs/landscape-kuhn.svg) and
[docs/landscape-liars.svg](docs/landscape-liars.svg), with the numbers in
the CSV files next to them.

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
$ cfr-solver scale -g leduc -n 4000000 --svg docs/scale.svg
```

![Exploitability against iterations for serial, shared and private parallel MCCFR on Leduc](docs/scale.svg)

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

![Leduc exploitability by nodes touched, with and without baselines](docs/leduc-vr.svg)

```
$ cfr-solver compare -g leduc --algorithms es,vr-es,os,vr-os -n 100000 --csv docs/leduc-vr.csv --svg docs/leduc-vr.svg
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

![Leduc exploitability by nodes touched, POS against outcome sampling](docs/pos-leduc.svg)

```
$ cfr-solver pos --game leduc --variants plain,learned,predictive,predictive/sweep,os,vr-os --iterations 1000000 --seeds 4 --per-decade 2 --samples 200 --csv docs/pos-leduc.csv --svg docs/pos-leduc.svg --variance-svg docs/pos-variance.svg
```

The second chart is the paper's Figure 2b measured at the root: the mean
squared error of the root estimate over 200 independent passes from the same
solver state, against the exact value. Without a baseline it stays between
12 and 145. Learned baselines bring it down to 6x10^-6 by 10^6 iterations.
Predictive baselines hit exactly zero (which the log axis cannot show, so
the line stops): at 3,162 iterations the least covered seed had seen 240 of
the 242 public states and the error was 3.6x10^-9, and from 10^4 on it is 0.
The sweep variant is zero from the first pass on, so it has no line.

![Mean squared error of the root value estimate](docs/pos-variance.svg)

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

![Liar's dice exploitability by nodes touched](docs/pos-liars.svg)

```
$ cfr-solver pos --game liars --variants "uniform=predictive,predictive=predictive/on:0.1,learned=learned/on:0.1,plain=plain/on:0.1,os,vr-os" --iterations 100000 --os-scale 16 --seeds 2 --per-decade 2 --csv docs/pos-liars.csv --svg docs/pos-liars.svg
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

## Continual resolving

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

![CFR+ resolving on Leduc with three kinds of opponent values](docs/continual-values.svg)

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

### Sampled re-solving

MCCR re-solves with outcome sampling, and Davis, Schmid and Bowling (2020)
argued that baselines make sampled re-solving competitive. With `keep` each
re-solve also starts from the previous solver's regrets and average sums,
matched by infoset key (Sustr et al.'s "keep" variant; `Table.transfer`).
Leduc, CFR+ weighting, 4 seeds, 10^5 iterations per solve:

```
$ dune exec cfr-solver -- continual -g leduc --seeds 4 --keep false,true --iterations 100,316,1000,3162,10000,31623,100000 --csv docs/continual-leduc.csv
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
$ dune exec cfr-solver -- continual -g leduc --seeds 4 --solvers cfr+,vr-os,pos,pos-learned,pos-predictive --keep true --iterations 100,316,1000,3162,10000,31623,100000 --cfr-iterations 10,30,100,300,1000,3000 --svg docs/continual-leduc.svg
```

![Sampled continual resolving on Leduc](docs/continual-leduc.svg)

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

### Depth-limited re-solving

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
$ dune exec cfr-solver -- deepstack -g leduc --iterations 30,100,300,1000,3000 --csv docs/deepstack-leduc.csv --svg docs/deepstack-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc5 --iterations 30,100,300,1000,3000 --csv docs/deepstack-leduc5.csv --svg docs/deepstack-leduc5.svg
```

| game | leaves | 30 | 100 | 300 | 1,000 | 3,000 | seconds at 3,000 |
|---|---|---:|---:|---:|---:|---:|---:|
| leduc | full depth | 0.0932 | 0.0145 | 0.00216 | 0.000492 | 0.000124 | 3 |
| leduc | exact | 0.112 | 0.0310 | 0.0126 | 0.00672 | 0.00401 | 771 |
| leduc | net | 0.109 | 0.0608 | 0.0607 | 0.0642 | 0.0627 | 6.2 |
| leduc5 | full depth | 0.0956 | 0.0114 | 0.00193 | 0.000244 | 0.0000683 | 8 |
| leduc5 | exact | 0.0766 | 0.0134 | 0.00327 | 0.000918 | 0.000873 | 1,193 |
| leduc5 | net | 0.103 | 0.0579 | 0.0559 | 0.0567 | 0.0582 | 10.6 |

![Depth-limited continual resolving on Leduc](docs/deepstack-leduc.svg)

![Depth-limited continual resolving on five-rank Leduc](docs/deepstack-leduc5.svg)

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

### Smoother leaves, and where the value net is trained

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
$ dune exec cfr-solver -- deepstack -g leduc --leaves full,exact,warm --query current,mean --warm 30 --iterations 30,100,300,1000 --csv docs/leaves-leduc.csv --svg docs/leaves-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves full,exact,warm --query current,mean --warm 30 --iterations 30,100,300,1000 --csv docs/leaves-leduc5.csv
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

![Leaf variants on Leduc](docs/leaves-leduc.svg)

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
$ dune exec cfr-solver -- rebel -g leduc --generations 3 --csv docs/rebel-leduc.csv --svg docs/rebel-leduc.svg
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

![Where the value net is trained](docs/rebel-leduc.svg)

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

### CFR-AVG as Theorem 5 states it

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
$ dune exec cfr-solver -- deepstack -g leduc --leaves exact,warm --query current,mean,solved --warm 30 --iterations 30,100,300,1000 --csv docs/solved-leduc.csv
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves exact,warm --query current,mean,solved --warm 30 --iterations 30,100,300,1000 --csv docs/solved-leduc5.csv
$ dune exec cfr-solver -- deepstack -g leduc --leaves full,exact,policy --query current,solved --iterations 30,100,300,1000 --csv docs/cfravg-leduc.csv --svg docs/cfravg-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves policy --iterations 30,100,300,1000 --csv docs/policy-leduc5.csv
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

![CFR-AVG as Theorem 5 states it, on Leduc](docs/cfravg-leduc.svg)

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
`docs/recycle-leduc.csv` and `docs/recycle-leduc5.csv`.

### Theorem 5 with a network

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
$ dune exec cfr-solver -- deepstack -g leduc --leaves exact,policy,net --query current,solved --floor 0.01 --iterations 30,100,300,1000 --csv docs/netsolved-leduc.csv --svg docs/netsolved-leduc.svg
$ dune exec cfr-solver -- deepstack -g leduc --leaves net --query solved --dagger 2 --iterations 30,100,300,1000 --csv docs/dagger-leduc.csv
$ dune exec cfr-solver -- deepstack -g leduc5 --leaves net,policy --query solved,current --floor 0.01 --dagger 2 --iterations 30,100,300,1000 --csv docs/netsolved-leduc5.csv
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

![Solved leaves from a network, on Leduc](docs/netsolved-leduc.svg)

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

### The policy leaf's holes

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

### Pool workers that retire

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

## Card abstraction

Real poker has too many hands to give each its own strategy, so solvers group
hands into buckets and solve the smaller game. How much that costs is usually
hard to know, because the real game is too big to evaluate. Here it isn't.
`Leduc.game` takes any deck, and with 13 ranks and two suits (`leduc13`, 26
cards, 166,349 histories, 5,148 infosets) the hands differ enough for buckets
to matter while an exact best response takes 0.2 s. An
abstraction is a function from a player's private card (and the board) to a
label. `Leduc.game ~abstraction` builds the abstract game over the same
histories, CFR+ solves it, `Abstraction.Make (Full) (Abs)` maps every real
infoset to its abstract one and lifts the strategy back, and the exploitability
is measured in the full game.

The features come from hand strength: HS(c, b) is the chance that card c beats
a random opponent card on board b, ties counting half. Before the board is
dealt the strength is a distribution, which the solver summarizes three ways:
its mean E[HS], its second moment E[HS^2] (which rewards hands whose strength
can still swing up), or the whole distribution as a 20-bin histogram. Scalar
features are bucketed by exact 1D k-means: on sorted values the clusters are
contiguous runs, so a dynamic program over split points finds the optimal
partition in O(k n^2). Histograms are clustered by k-medians under earth
mover's distance with k-means++ seeding. In one dimension EMD is the L1
distance between the two CDFs, so the best center of a cluster is the
pointwise weighted median of its members' CDFs (itself a valid CDF), and every
Lloyd step can only lower the cost.

```
$ cfr-solver abstract -n 4000 --csv docs/abstraction.csv --svg docs/abstraction.svg
leduc13: 4000 iterations of cfr+ per abstraction, 44 jobs in 112.5 s
```

The 44 abstract games run side by side on the domain pool. The exact game
after the same 4,000 iterations is at 3.1e-5, so everything above that is the
abstraction.

![Exploitability of first-round abstractions of leduc13](docs/abstraction.svg)

| round 1 buckets | 1     | 2     | 3      | 4      | 5      | 6      | 8       | 10      |
|-----------------|------:|------:|-------:|-------:|-------:|-------:|--------:|--------:|
| E[HS]           | 0.821 | 0.198 | 0.0493 | 0.0341 | 0.0219 | 0.0246 | 0.0115  | 0.0097  |
| E[HS^2]         | 0.821 | 0.180 | 0.0555 | 0.0511 | 0.0292 | 0.0175 | 0.0068  | 0.0013  |
| EMD histogram   | 0.821 | 0.170 | 0.157  | 0.0320 | 0.0290 | 0.0272 | 0.0223  | 0.0106  |

Here round 2 keeps the exact card and board. Playing the first round blind
costs 0.82 chips a hand; three E[HS] buckets bring it down to 0.049. No feature wins
everywhere. The histograms are best at 2 and 4 buckets, E[HS^2] from 6 on, and
at 10 buckets it is 7 to 8 times better than the other two. More buckets is not always
better either: E[HS] gets worse from 5 to 6. The two partitions aren't nested,
so this isn't quite the refinement pathology of Waugh et al. (2009), but it is
the same warning. The histograms have less to work with than in hold'em: every
card has the same spike of mass 1/25 at HS = 1 (pairing the board), and
otherwise only two strengths, board above or below the card.

![Exploitability of second-round abstractions of leduc13](docs/abstraction-round2.svg)

The second chart keeps round 1 exact and buckets round 2 by HS. With perfect
recall the key is the card plus the bucket; with imperfect recall the player
forgets the card and keeps only the bucket (and the betting). Hand strength
alone stalls at about 0.1 however many buckets it gets, because on leduc13 it
takes only 13 values: card c with the board above it has HS (2c + 0.5)/24,
exactly the same as card c + 1 with the board below it. Those are different
spots (in the second the opponent can pair the board), and no bucketing of HS
can tell them apart. Forgetting the card is cheap by comparison: imperfect
recall reaches 0.094 with 438 infosets, better than any perfect-recall version
up to 1,188 (best 0.109), which matches what Johanson et al. (2013) found in
hold'em. Keeping the public board in the key and bucketing only the private
card removes the floor and reaches the exact game at 13 buckets. CFR+ has no
convergence guarantee with imperfect recall, so I also ran 1,000 iterations:
the round 2 values moved by up to 20%, and imperfect recall still came out
ahead of perfect recall.

## Hand evaluator

`Hand.eval` scores 5 to 7 hold'em cards as one int where higher wins: the
category in the top bits, then up to five ranks in 4-bit fields. It builds a
13-bit rank mask per suit and four masks for ranks seen once, twice, three and
four times (each card ORs into the next mask up), and reads popcounts, top
bits and straights from 8,192-entry tables. The tests enumerate all 2,598,960
five-card hands and get the textbook category counts (40 straight flushes, 624
quads, and so on up to 1,302,540 high cards) and 7,462 distinct values, and a
qcheck property checks that seven cards score the best of their 21 five-card
subsets. The bench enumerates all 133,784,560 seven-card hands, checks the
published counts and 4,824 distinct values, and exits non-zero if anything is
off. It does 41 million hands a second on one core, up from 14 million when
popcount and the top bit were recursive functions.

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

![Exploitability against iterations on a fixed-limit river](docs/river.svg)

After 4,000 iterations, as a share of the pot: CFR 4.4e-2%, linear CFR
2.3e-3%, CFR+ 4.2e-4% and DCFR 8.9e-5%. The ranking matches Leduc except
that DCFR finishes ahead of CFR+ here.

**Exact values.** `--exact` also writes the river as an ordinary game (chance
deals every compatible pair of hands, weighted by the ranges) and solves its
sequence-form LP in exact rationals with the simplex from
[Exact equilibria](#exact-equilibria). That only fits small ranges, since the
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

![Exploitability against iterations on a fixed-limit turn](docs/turn.svg)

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
    --sizes 2,4,8,16,32,64,128 --svg docs/buckets.svg
```

![Exploitability in the exact turn tree against buckets per street](docs/buckets.svg)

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
    --svg docs/turn-buckets-twotone.svg
```

![Exploitability against turn buckets for four features, two-tone turn](docs/turn-buckets-twotone.svg)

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
`docs/turn-buckets.svg`.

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
    --grid 0.25,2,0.025 --svg docs/translation.svg
```

![Exploitability of a translated strategy against the off-tree bet size](docs/translation.svg)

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
$ cfr-solver resolve --board "Qs Jh 8d 5c" --pot 4 --limit 1 -n 500     --oop "22+, A2s+, K9s+, QTs+, JTs, T9s, 98s, A9o+, KTo+, QJo"     --ip "22+, A2+, K5+, Q8+, J8+, T8+, 97s+, 86s+, 75s+"     --blueprint 10,30,100,300 --river-buckets 16 --svg docs/resolve-buckets.svg
```

![Exploitability of the blueprint and of the stitched strategies](docs/resolve-buckets.svg)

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
`docs/resolve.svg`.

## Building

Needs OCaml 5.1 or newer and opam.

```
opam install . --deps-only --with-test
dune build
dune test
dune exec cfr-solver -- solve --help
```

## How it works

**Games.** A game is a module with a history type and one function,
`node : history -> history node`:

```ocaml
type 'h node =
  | Terminal of float                  (* payoff to player 0 *)
  | Chance of (float * 'h) list
  | Decision of { player : player; infoset : string; actions : (string * 'h) list }
```

Solvers are functors over this signature, so `Cfr.Make (Kuhn)` and
`Best_response.Make (Kuhn)` work for any game that follows the contract (keys
unique per player, same actions at every history of an infoset, perfect
recall). The test suite checks that contract by walking the whole tree.

**Compiled tree** (`lib/tree.ml`). `node` is lazy, so walking it rebuilds
lists and infoset-key strings on every visit. The solver builds the tree once
instead, numbers the infosets, and keeps regrets, strategy sums and the cached
strategy in flat float arrays where infoset i owns a contiguous slice. On Leduc
that took 10,000 iterations of vanilla CFR from 3.63 s to 0.17 s with the same
output to the last printed digit. The walks don't allocate either: reach
probabilities live in a per-depth float array and each call writes its value
into a one-slot float array, because OCaml boxes a float passed to or returned
from a recursive function. `dune exec ./bench/bench.exe` measures it on a
Ryzen 7 7800X3D: full-tree CFR walks about 100 million nodes a second (1.8
million vanilla iterations a second on Kuhn, 57,000 on Leduc), external
sampling about 78 million and outcome sampling about 51 million, with 0 words
allocated per sampled iteration.

**CFR** (`lib/cfr.ml`). Each iteration walks the tree once, carrying both
players' reach probabilities and chance's. At a decision it adds
`opponent reach x chance reach x (v(a) - v)` to each action's regret and the
player's own reach times the current strategy to the strategy sum. The next
strategy comes from regret matching, and the average strategy is what
converges. One detail matters: an infoset is visited once per history inside
it, so the current strategy is computed once per iteration and cached.
Recomputing it on every visit still converges at about the same speed, but it
is a different algorithm, and the exact check against OpenSpiel's two-iteration
values catches it.

**Variants.** CFR+, linear CFR and discounted CFR all fit one rule from Brown
and Sandholm's DCFR paper: at the end of iteration t, multiply positive
regrets by t^alpha / (t^alpha + 1), negative regrets by t^beta / (t^beta + 1),
and give iteration t weight t^gamma in the average strategy. Vanilla CFR is
(inf, inf, 0), CFR+ is (inf, -inf, 1), so negative regrets reset to zero every
iteration, linear CFR is (1, 1, 1) and the recommended DCFR is (1.5, 0, 2). The
solver implements that rule once, and the variants are just parameters plus
one switch: all except vanilla update the players alternately, player 1 on
each iteration playing against player 0's freshly updated strategy. That
switch matters. CFR+ with simultaneous updates fails OpenSpiel's CFR+
convergence test.

DCFR+ is (1.5, -inf, 4) in the same rule. The predictive variants add one
switch more: match on the stored regrets plus the last pass's instantaneous
regrets instead of the stored regrets alone.

**Dilated FTRL** (`lib/dilated.ml`). Works on the sequence form instead of
regrets. Each iteration walks the tree once with both players' current
strategies, adds every leaf's payoff times chance and opponent reach to the
last sequence of each player, and then recomputes both strategies from the
cumulative payoffs in one bottom-up pass over the infosets
(`Dilated.response`).

**Monte Carlo CFR** (`lib/mccfr.ml`). Instead of walking the whole tree,
each iteration samples part of it and updates regrets with estimates whose
expectation is exactly the full-tree update. External sampling (Lanctot et al.,
2009) takes one traversal per player: chance and the opponent each sample one
action from their current strategy, while every action of the traversing
player is explored. The sampling probabilities cancel against the reach
weights, so the regret update is just `v(a) - v` on the sampled values. The
opponent's strategy sum gets their current strategy added at every visit,
which in expectation is their own reach times chance reach; the chance factor
is the same on every iteration for a given infoset, so it drops out when the
sum is normalized. Outcome sampling follows a single path: the traversing
player samples from a mix of 60% uniform and 40% current strategy (OpenSpiel's
default), the terminal payoff is divided by the probability of having sampled
that path, and the regret of the sampled action gets `w (1 - sigma(a))` while
the others get `-w sigma(a)`. Both share the regret tables and the per-pass
strategy cache with full-tree CFR (`lib/table.ml`). Each solver owns a
SplitMix64 generator, and `split` hands out a copy seeded from the parent's
next output.

**Best response** (`lib/best_response.ml`). The responder has to pick one
action per infoset without seeing the opponent's card. So the solver first
gathers every history in each of the responder's infosets with its weight
(chance times opponent reach), then picks the action with the highest weighted
sum, deciding deeper infosets first through memoized recursion. Exploitability
is half the sum of the two best-response values (the convention OpenSpiel
uses), and it is zero exactly at an equilibrium.

## Testing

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

## License

MIT
