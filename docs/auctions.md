# Auctions and general-sum games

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

![Bid functions against theory](img/auction-bids.svg)

```
$ cfr-solver auction-bids --svg docs/img/auction-bids.svg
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

![Revenue against the reserve](img/auction-reserve.svg)

```
$ cfr-solver auction-reserve --svg docs/img/auction-reserve.svg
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

---

[All write-ups](README.md) · Next: [A market-making game](market-game.md)
