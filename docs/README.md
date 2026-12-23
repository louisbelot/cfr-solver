# cfr-solver: write-ups

Each page has the method, the commands that produced its numbers and what they
were checked against. Figures are in [`img/`](img) and their raw curves in
[`data/`](data).

## Games

- [Kuhn, Leduc and Liar's dice](small-games.md): The benchmark games, with solved strategies next to the published ones.
- [Goofspiel](goofspiel.md): Hidden bids with CFR, open bids by dynamic programming in exact fractions.
- [Phantom tic-tac-toe](phantom.md): A game with 2 x 10^10 histories, solved by sampling over compact integer keys.
- [Auctions and general-sum games](auctions.md): First-price, Vickrey and all-pay auctions, and exact equilibria when the game is not zero-sum.
- [A market-making game](market-game.md): The interview game "make me a market", solved.
- [Figgie](figgie.md): Jane Street's card game: rules engine, exact hand values, five bots and an MCCFR agent.

## Algorithms

- [Convergence](convergence.md): Seven full-tree variants on the same budget, the predictive ones, and tuning the discounts.
- [Exact equilibria](exact.md): The sequence-form LP in rational arithmetic, with its own bignums and simplex.
- [Monte Carlo CFR](monte-carlo.md): Parallel sampling on OCaml 5 domains, discounting, baselines and public outcome sampling.
- [Deep CFR](deep-cfr.md): Deep CFR and SD-CFR on a neural network written from scratch.

## Hold'em

- [River and turn subgames](holdem.md): Vector CFR over full ranges, shrinking the turn, bet-size translation and safe re-solving.
- [Card abstraction](abstraction.md): Hand-strength and earth mover's buckets with their exact cost, and the hand evaluator.
- [Continual resolving](continual-resolving.md): Re-solving at every decision, DeepStack-style depth limits, and value networks at the leaves.

## More than two players

- [Three players](three-players.md): CFR without its guarantee: three-player Kuhn and Leduc.
- [Teams](teams.md): Two players against one, with and without a shared plan.
- [Correlated equilibrium](correlated.md): Extensive-form correlated equilibria of Sheriff and Battleship, and the correlation DAG.
- [Steering learners](steering.md): A mediator that pays learners toward the best equilibrium, and finding that equilibrium by learning.

## Beating an opponent

- [Exploiting an opponent](exploiting.md): Restricted Nash and data-biased responses, and a lower bound on exploitability from local best response.
- [Populations of best responses](psro.md): PSRO with a warm-started LP, replicator dynamics and alpha-rank.

## Reference

- [How it works](how-it-works.md): The game signature, the compiled tree, and each solver in a paragraph.
- [Testing](testing.md): What every solver is checked against.
- [In the browser](browser.md): The js_of_ocaml build, the river solver page, and playing against a solved strategy.
