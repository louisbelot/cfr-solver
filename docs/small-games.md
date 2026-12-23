# Kuhn, Leduc and Liar's dice

## Kuhn poker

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

![Exploitability against nodes touched in Liar's dice](img/liars.svg)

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

---

[All write-ups](README.md) · Next: [Goofspiel](goofspiel.md)
