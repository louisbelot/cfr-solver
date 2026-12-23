# Deep CFR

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
$ dune exec cfr-solver -- deep -g leduc -n 100 -k 1000 --domains 8 --svg docs/img/deep-leduc.svg
iteration  traversals     current      sd-cfr         net       exact     tabular  seconds
        1        1000   1.902e+00   2.374e+00   2.460e+00   2.374e+00   6.407e-01      4.1
       10       10000   1.069e+00   5.306e-01   5.822e-01   6.419e-01   1.255e-01     44.6
       20       20000   8.815e-01   3.087e-01   3.083e-01   2.544e-01   9.681e-02     89.7
       50       50000   1.756e+00   2.303e-01   2.386e-01   1.290e-01   6.262e-02    257.8
      100      100000   2.781e+00   1.386e-01   1.855e-01   6.284e-02   3.911e-02    468.0
```

![Deep CFR on Leduc against exact memories and tabular external sampling](img/deep-leduc.svg)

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

## Training on several domains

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

## Faster kernels and bigger batches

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

---

[All write-ups](README.md) · Next: [River and turn subgames](holdem.md)
