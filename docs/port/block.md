# Block gain

Authority: official rulebook v2.30 p.24, Block entry (rendered page inspected).
Player Block is capped at 20. The player-board cap does not apply to enemies.
The engine now reports requested and actual Block gained through the same
operation that updates state. Resource expressions allow doubling existing
Block without introducing a separate doubling operation.

Intentional Python correction: `_gain_player_block` in `game/engine.py` adds
without the printed cap; Elixir clamps player Block at 20. Tests cover initial
Block from 0 through 20, zero/positive/large gains, enemy Block above 20,
composed doubling, state independence and consequence agreement. Python parity
is applicable only below the cap; do not overwrite the official expectation
with Python's out-of-range result.

This is the base operation. Later sections document passive card bonuses and
Block-gain triggers. Token availability and full-game parity remain outside
this base-operation verification.

## Juggernaut: gain reaching the cap

Python's `powers.juggernaut` tests `state.block < 20` after the gain. This
suppresses its ability when Block rises from 19 to 20 (or crosses 20, since
Python does not cap the resource). Imported `BoardGame:BGJuggernaut` instead
says that whenever you gain Block, deal damage; it includes no post-gain
less-than-20 restriction. Combined with the official p.24 Block cap, a gain
from 19 to 20 gains one Block and triggers once, while a gain at 20 gains
nothing and cannot trigger. This intentionally corrects Python, using the
shared actual `block_gained` event rather than a catalog-specific threshold.
A request for several Block is still one gain event, not one per point.
Distinct printed Block grants remain separate events; a later gain cannot
retroactively suppress an earlier positive-gain trigger. Fresh physical-card
verification remains pending. No Java source was consulted.

The parameterized triggered-Power fixture harness preserves Python's actual
Block and target results beside separately classified cap/actual-gain expected
results. Focused tests cover partial gains, zero requests, full storage,
separate grants, deferred targets, captured stacks, absorption, and hit-token
independence.

## Passive card Block bonuses

`Effect.gain_card_block/2` composes ordinary capped Block gain with a live,
owner-scoped `Quantity.resource(owner, :card_block_bonus)` read. Each Power
may supply a typed `card_block_bonus` quantity, bound to its current stack count.
Definitions and consequences expose the same numerical addition. Ordinary
`gain_block` remains suitable for abilities and for operations without a printed
Block icon, such as Entrench doubling the stored Block. No actor-resource copy
or Power-key dispatch is needed.

Starting evidence: imported `BoardGame:BGFootwork` says each Block icon on the
owner's Attacks and Skills gains one Block. Python's `player_dexterity` and
`_resolve` apply it to individual card grants and repeated grants, while
`DOUBLE_BLOCK` and ordinary Power-triggered Block are excluded. Existing card
Block icons now use the shared constructor; Second Wind multiplies the modified
per-card amount by the exhausted count. Separate conditional icons remain
separate grants. Wish/Iron Wave option bodies carry their parent card's Block
grant semantics. Future explicitly unmodified grants can use `gain_block`.

The shared basic-card generator accepts a Dexterity matrix. Actual Python cases
cover Defend, Deflect, Blur, and Entrench at 0/1/3/999 bonus and near-cap Block;
raw Python Block is preserved beside the official cap correction. Focused tests
also cover repeated Rage/Spirit Shield grants, Second Wind multiplication,
owner scope, stacked independent definitions, codec exchange, numerical
mechanics and exact preview. Fresh printed Footwork verification is pending;
no negative Dexterity source is introduced by this non-Defect card/Power scope.

Wallop intentionally differs from Python with a passive card bonus. Its imported
text contains a Block icon, and Footwork applies to each such icon on Attacks
and Skills. Python's damage-linked Block branch omits Dexterity; Elixir adds
the bonus to Wallop's HP-loss-derived Block grant. Shared fixtures preserve
Python's unmodified Block beside the imported-text correction. This interpretation
is based on the available written card text; fresh physical verification remains
pending, including the no-unblocked-damage case (zero derived Block plus bonus).
