# Flash of Steel

Module: `Spire.Content.BoardGame.Cards.FlashOfSteel`. Uncommon colorless Attack,
cost 0. Hit for 1 damage, draw 1 card, then Exhaust. The upgrade preserves both
printed effects and finishes in discard instead. Damage uses the same Strength
and Weak/Vulnerable rules as other hits; cleanup is represented separately.

Python `cards/flash_of_steel.py` and inspected Java
`cards/BGColorless/BGFlashOfSteel.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on values, cost, order,
Exhaust and its removal on upgrade. Java confirms rarity/colorless metadata.
Independent printed-card checks remain pending.

The basic-card harness captures 96 actual Python nonlethal plays across both
versions, Strength 0/2, Weak 0/1, Vulnerable 0/1/3, enemy Block 0/3 and two seeds.
Tests compare exact resources, statuses, hand/draw/discard/Exhaust piles, RNG,
previews and definition exchange. Short draw supply and reshuffle cases are
covered; unknown draws stop previews after the observable hit.

Separate fixtures retain Python's printed draw after killing the last enemy.
Elixir follows immediate victory (rulebook v2.30 p.13), skipping that draw while
retaining base Exhaust or upgraded discard cleanup. A Dark Embrace interaction
checks both lethal and surviving-target cases: its living-enemy guard prevents
an Exhaust draw after victory; with an enemy alive, only the base queues the
extra draw after the printed one. Exact known-draw previews are verified.
This documents the terminal correction and shared lifecycle behavior rather
than claiming raw parity in corrected or inline-trigger interactions. Printed
checks, unported modifiers and forced-play mechanics remain in the final audit.
