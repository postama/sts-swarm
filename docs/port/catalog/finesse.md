# Finesse

Module: `Spire.Content.BoardGame.Cards.Finesse`. Uncommon colorless Skill,
cost 0. Gain 1 Block, draw 1 card, then Exhaust. The upgrade keeps the same
printed effects and finishes in discard instead. These are shared Block/draw
effects and an explicit cleanup-destination change, not an increased Block
value inferred from the video-game card.

Python `cards/finesse.py` and inspected Java `cards/BGColorless/BGFinesse.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, values, order,
Exhaust and its removal on upgrade; Java confirms rarity/colorless metadata.
Independent printed-card checks remain pending.

The basic-card harness captures 16 Python plays covering both versions,
Block 0/19, blocked/unblocked draws and two seeds. Tests compare exact resources,
piles including Exhaust, RNG, previews and definition exchange. Additional
tests show that a played copy cannot draw itself; the upgraded copy becomes
available to a later reshuffle only after cleanup, while the base stays in
Exhaust. Replaying the upgrade at the Block cap grants zero actual Block.

A Dark Embrace interaction verifies that both versions finish the printed draw
first, but only the base queues the later Exhaust draw. Rulebook v2.30 p.12/p.18
supports the lifecycle/timing; p.24 supplies the Block cap. The interaction is
an Elixir behavior check, not a Python callback-parity or learning claim.
