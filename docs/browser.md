# In the browser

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

![The browser version on Leduc hold'em](img/web.jpg)

The nodes-touched axis is the fair one for sampling. With seed 1 on Leduc,
2,000 CFR+ iterations touch 7.8 million nodes and reach 8.3e-5; 100,000
iterations of external sampling CFR touch 4.4 million and reach 0.040; 400,000
of outcome sampling CFR touch 6.3 million and reach 0.13. One full iteration
on Leduc is only 3,878 nodes, so at these budgets CFR+ is far ahead, and
sampling earns its keep on trees too big to sweep.

The second tab solves a fixed-limit hold'em river over full ranges with the
public-tree solver described under [Hold'em subgames](holdem.md#holdem-subgames): any
board, pot, bet, raise cap and range strings. It charts exploitability as a
share of the pot, lists every public node with its action mix over the hands
that reach it, and for the selected node draws the 13x13 grid of hand classes.
Each cell fills to the share of that class still in the player's range at the
node (combos blocked by the board don't count) and splits by the average
strategy; clicking a cell lists its combos. The default spot (Qs Jh 8d 5c 2s,
pot 6, bets of 1, both ranges random) runs 1,000 DCFR iterations in 4.2 s in
the browser and ends at 0.00133% of the pot with the first player at -0.0822
chips, the numbers `cfr-solver subgame` prints for that spot.

![The river tab: public tree and hand grid](img/web-river.jpg)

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

---

[All write-ups](README.md)
