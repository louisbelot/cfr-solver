# cfr-solver

[![ci](https://github.com/louisbelot/cfr-solver/actions/workflows/ci.yml/badge.svg)](https://github.com/louisbelot/cfr-solver/actions/workflows/ci.yml)

Game-theory-optimal strategies for games with hidden information, computed in
OCaml with counterfactual regret minimization (CFR). It goes from Kuhn poker,
where the answer is known in closed form, to hold'em turns with both players
holding every hand.

**[Run the solver in your browser](https://louisbelot.github.io/cfr-solver/)**: the
same OCaml code, compiled to JavaScript.

![Exploitability against nodes touched in Leduc hold'em](docs/img/leduc.svg)

Exploitability in Leduc hold'em against the work done, for six algorithms. It is
the average amount a perfect opponent wins against the strategy, so zero is an
equilibrium. After the same work, CFR+ is about 4,000 times less exploitable than
the original algorithm.

## Some results

- **Leduc solved exactly.** The game value comes out as a fraction with a 31-digit
  numerator, -0.085606 a hand for the first player, from a simplex in rational
  arithmetic that takes 0.27 s. [Exact equilibria](docs/exact.md)
- **Hold'em rivers in under a second.** With all 1,081 hands on both sides and
  limit betting, 1,000 iterations take 0.61 s and leave 0.0013% of the pot on the
  table. [River and turn subgames](docs/holdem.md)
- **Two solvers, one answer.** On small ranges the exact LP and the CFR solver
  agree on a river's value to 9e-6 chips. [River and turn subgames](docs/holdem.md)
- **100 million nodes a second** on one core for full-tree CFR, because the tree is
  compiled into flat arrays and the walk does not allocate.
  [How it works](docs/how-it-works.md)
- **Figgie, Jane Street's trading game**, has exact Bayesian hand values and an
  agent trained on an abstraction of it. [Figgie](docs/figgie.md)

## Quick start

Needs OCaml 5.1 or newer and opam.

```bash
opam install . --deps-only --with-test
dune build
dune exec cfr-solver -- solve -n 10000
```

```
kuhn: 10000 iterations of cfr in 0.00 s
game value      -0.055546 (player 0)
exploitability  2.318e-03

player 0
  J    p 0.792  b 0.208
  Q    p 1.000  b 0.000
  Qpb  p 0.449  b 0.551
  K    p 0.387  b 0.613
  ...
```

Kuhn poker is worth -1/18 = -0.0556 to the first player, who bluffs a jack with
some probability alpha and bets a king three times as often. That is what the
solver found: 0.208 and 0.613. `cfr-solver play` deals you hands against a solved
strategy, and `cfr-solver --help` lists the rest.

A game is one function, and every solver is a functor over it:

```ocaml
type 'h node =
  | Terminal of float
  | Chance of (float * 'h) list
  | Decision of { player : player; infoset : string; actions : (string * 'h) list }

module Solver = Cfr.Make (Kuhn)
```

## Write-ups

| Topic | Pages |
|---|---|
| Games | [Kuhn, Leduc and Liar's dice](docs/small-games.md) · [Goofspiel](docs/goofspiel.md) · [Phantom tic-tac-toe](docs/phantom.md) · [Auctions and general-sum games](docs/auctions.md) · [A market-making game](docs/market-game.md) · [Figgie](docs/figgie.md) |
| Algorithms | [Convergence](docs/convergence.md) · [Exact equilibria](docs/exact.md) · [Monte Carlo CFR](docs/monte-carlo.md) · [Deep CFR](docs/deep-cfr.md) |
| Hold'em | [River and turn subgames](docs/holdem.md) · [Card abstraction](docs/abstraction.md) · [Continual resolving](docs/continual-resolving.md) |
| More than two players | [Three players](docs/three-players.md) · [Teams](docs/teams.md) · [Correlated equilibrium](docs/correlated.md) · [Steering learners](docs/steering.md) |
| Beating an opponent | [Exploiting an opponent](docs/exploiting.md) · [Populations of best responses](docs/psro.md) |
| Reference | [How it works](docs/how-it-works.md) · [Testing](docs/testing.md) · [In the browser](docs/browser.md) |

The [index](docs/README.md) has a line on each page, and [DEVLOG.md](DEVLOG.md)
is the history.

## Layout

| Folder | Contents |
|---|---|
| `lib` | games, solvers, LPs, the neural network |
| `bin` | the command line |
| `test` | alcotest and qcheck suites, run with `dune test` |
| `bench` | benchmarks, run with `dune exec ./bench/bench.exe` |
| `web` | the js_of_ocaml page |

## License

MIT
