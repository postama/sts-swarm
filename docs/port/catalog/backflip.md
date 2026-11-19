# Backflip

Module: `Spire.Content.BoardGame.Cards.Backflip`. Common Silent Skill,
cost 1. Gain 1 Block (2 upgraded), then draw 2 cards. The definition is an ordered
sequence of shared effects. Python `cards/backflip.py` and inspected Java
`cards/BGGreen/BGBackflip.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, values, order and upgrade;
Java confirms character and rarity. Independent printed-card verification is
pending.

The basic-card reference harness records 16 actual Python plays covering both
versions, Block 0/19, blocked/unblocked draws and two seeds. The initial draw
pile is short enough to require a reshuffle. Tests compare exact piles,
resources, RNG, previews, definition exchange and name invariance. Raw Python
Block above 20 is retained alongside the official p.24 cap correction.

Additional tests start with eleven other held cards and verify that both new
cards enter the hand, following rulebook v2.30 p.18's absence of a hand limit.
Known draws yield exact consequences; unknown draws stop previews after the
observable Block gain, preserving the unseen identities and playing-card
position. These checks verify execution and information boundaries, not learned
generalization.
