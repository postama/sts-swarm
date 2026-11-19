# Calculated Gamble

Module: `Spire.Content.BoardGame.Cards.CalculatedGamble`. Uncommon Silent Skill,
cost 0. Snapshot the hand size after the played card leaves the hand, discard
the whole remaining hand in one manual action, then draw the saved count.
The base Exhausts; the upgrade finishes in discard. Newly discarded cards can
be reshuffled into the printed draw, but the card being played cannot.

The composition uses shared `Program.snapshot`, `Program.transfer_all` and
ordinary draw. The model-facing tree preserves the saved count, simultaneous
discard timing and subsequent draw rather than hiding the relationship behind
a special Calculated Gamble operation.

Python `cards/calculated_gamble.py` and pinned Java
`cards/BGGreen/BGCalculatedGamble.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish cost and the upgrade's
removal of Exhaust. Java supplies character/rarity and delegates the body to
the external `CalculatedGambleAction`; that delegated implementation is not in
the pinned checkout and has not been independently inspected. The Python
`DISCARD_HAND_AND_DRAW` branch supplies the snapshot/discard/draw semantics.
Independent printed-card verification remains pending.

`scripts.port_calculated_gamble_fixtures` records 96 actual Python plays across
both variants, hand sizes 0/1/4, draw sizes 0/2, discard sizes 0/2, drawing
enabled/blocked and two RNG seeds. Tests compare exact piles, Energy, retained
memory, manual discards and RNG, including redraws of discarded physical copies.
Empty hands do not request choices or draws. Blocked draws still discard the
whole hand. Unknown draws stop previews after the observable discard; fully
known draws provide exact consequences. Definition and state exchange and
renaming invariance are also checked.

## Reference discrepancy: After Image

The fixture retains an actual Python play of After Image followed by a
nonempty Calculated Gamble. Python records one manually discarded card but
grants zero Block: its `DISCARD_HAND_AND_DRAW` branch calls `_on_manual_discard`
without the `DISCARD_ACTION` trigger emitted by `_discard_chosen_hand`.

Elixir treats the whole-hand manual discard as one action, so After Image
queues one Block. This follows the shared semantics and the pinned English
After Image card/Power localization, which applies to discarding one or more
cards during the turn. The mod Power implementation patches `DiscardAction`,
whereas this card delegates to `CalculatedGambleAction`; that Java interaction
is not independently verified. This is an explicit reference discrepancy and
provisional interpretation, not an officially verified correction. Printed
After Image/Calculated Gamble evidence remains required for final rule audit.

An additional Elixir interaction uses Reflex, Tactician, After Image and Dark
Embrace. The full printed draw finishes before the discard abilities resolve.
They share a selectable window; the base card's cleanup and Tactician's later
Exhaust create later Dark Embrace windows. Tests choose Tactician first, then
Reflex and After Image, and verify the later draws, Energy, Block, physical
zones and action count. Rulebook p.12 supports printed-program-before-trigger
timing; p.18 confirms Dark Embrace's Exhaust draw. Card-specific values remain
secondary-reference checks. This interaction is not claimed as Python parity.
