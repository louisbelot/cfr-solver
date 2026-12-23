# Figgie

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

![Counter's profit against its quote edge](img/figgie-edge.svg)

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
$ cfr-solver figgie-edge --edges 20 --games 1500 --svg docs/img/figgie-edge.svg
```

## Solving an abstracted Figgie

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

## Long games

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

## A local best response with the real action set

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

## Searching the abstraction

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

---

[All write-ups](README.md) · Next: [Convergence](convergence.md)
