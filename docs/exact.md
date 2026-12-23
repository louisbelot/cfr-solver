# Exact equilibria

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

![Exact exploitability of CFR variants on Kuhn](img/exact-kuhn.svg)

Float and exact best responses agree to three digits down to about 1e-13. Below
that they drift apart (PDCFR+ at 10,000 iterations: 2.36e-16 by the float best
response, 1.88e-16 exactly), but the exact curve flattens in the same place.
From 5,000 to a million iterations PDCFR+ wanders between 5.3e-17 and 7.5e-16
exactly, and PCFR+ flattens between 7.5e-16 and 2.9e-15 after 200,000. The floor is
in the strategy itself, which is accumulated and normalized in doubles, and
not in the float best response that measures it.

---

[All write-ups](README.md) · Next: [Monte Carlo CFR](monte-carlo.md)
