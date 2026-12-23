# A market-making game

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

![Maker's loss against quoted width](img/market-width.svg)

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

---

[All write-ups](README.md) · Next: [Figgie](figgie.md)
