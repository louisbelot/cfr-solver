# Teams

## Two against one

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
$ dune exec cfr-solver -- team -r 12 --svg docs/img/team-kuhn12.svg
kuhn3-r12: 144 infosets, dcfr 20000 iterations, nash conv 1.967e-04
adv       nash   nash-br   marg-br    tmecor   vs-nash  columns  support    secs
1      +0.0447   +0.0447   -0.0217   +0.0664   +0.3892       95       11    7.11
2      +0.0077   +0.0077   -0.0510   +0.0380   +0.1972       72       14    4.38
3      -0.0524   -0.0525   -0.1093   -0.0140   +0.3483       62        9    3.48
```

![Gap between the bounds of TMECor column generation on twelve-rank Kuhn](img/team-kuhn12.svg)

The chart shows the best upper bound so far minus the restricted LP value.
Gaps below 1e-9 are left off, so each curve stops one column before the
bounds meet.

## Without the device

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
$ dune exec cfr-solver -- tme --svg docs/img/tme-kuhn.svg
kuhn3: dcfr 20000 iterations, nash conv 1.170e-08, gap 1.000e-06

adv    nash-br       tme    tme-up    tmecor     price      root   nodes    warm   pivots     secs
1     +0.02612  +0.03646  +0.03646  +0.03788   0.00142  +0.03788      17      16      699     0.09
2     +0.02083  +0.02368  +0.02368  +0.02652   0.00283  +0.02652     679     665     7334    32.69
3     -0.04696  -0.04167  -0.04167  -0.04167   0.00000  -0.04167       3       2     1233     0.10

adversary 1: tme >= 7/192
adversary 2: tme >= 1897794158031362601219479/80134213299811439534407680
adversary 3: tme >= -1/24
```

![Gap between the bounds of the TME branch and bound on four-rank Kuhn](img/tme-kuhn.svg)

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

---

[All write-ups](README.md) · Next: [Correlated equilibrium](correlated.md)
