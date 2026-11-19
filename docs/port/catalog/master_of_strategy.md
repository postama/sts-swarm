# Master of Strategy

Module: `Spire.Content.BoardGame.Cards.MasterOfStrategy`. Rare colorless Skill,
cost 0, draw 3 cards (4 upgraded), then Exhaust. It uses ordinary draw and the
shared played-card cleanup lifecycle. There is no character assignment in the
current colorless registry representation.

Python `cards/master_of_strategy.py` and inspected Java
`cards/BGColorless/BGMasterOfStrategy.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, counts, Exhaust and
upgrade; Java confirms rarity/colorless metadata. Printed checks remain pending.

The basic-card harness records 16 actual Python plays covering both versions,
drawing enabled/blocked, two starting Block values and two seeds, including
short draw supply and reshuffling. It compares exact resources, piles, RNG,
previews and definition exchange. Independent full-supply tests verify three
versus four printed draws before the Exhaust-triggered Dark Embrace draw.
These tests run with zero Energy after playing the setup Power and preserve
exact known-draw previews. Trigger timing follows rulebook v2.30 p.12/p.18.
The interaction is an Elixir behavior check rather than a Python callback-parity
claim; definition/name invariance is not evidence of learned transfer.
