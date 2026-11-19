# Concentrate

Module: `Spire.Content.BoardGame.Cards.Concentrate`. Uncommon Silent Skill,
cost 0, Exhaust. Select any number of other hand cards (source limit 99),
discard them in one action, then gain that much Energy. The upgrade adds one
Energy even if the selection is empty. Energy remains capped at 6.

The definition uses shared simultaneous choice, selected-count quantity,
one-time post-selection effect and cleanup. It does not use a global discard
counter: earlier discards and later triggered draws cannot change this reward.

Sources are Python `cards/concentrate.py` and inspected Java
`cards/BGGreen/BGConcentrate.java`, `actions/BGConcentrateAction.java` and
`patches/DiscardInOrderOfEnergyCostPatch.java`, pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. They confirm cost, Exhaust,
optional selection, reward count and unconditional upgrade bonus. Java
explicitly invokes After Image once for a nonempty selected set and sorts
selected cards by descending current Energy cost. Independent printed-card
verification, including whether this physical pile order is required, remains
pending. The sort is represented explicitly as secondary-reference behavior.

`scripts.port_concentrate_fixtures` records 18 actual Python scenarios across
variants, zero/one/three other cards and initial Energy 0/4/6. Every legal subset
is compared, including no cards. Distinct selected-card costs verify exact
discard pile order. Tests compare hand/discard/Exhaust piles, retained-copy
memory, manual discards, one-per-action counts, Energy and the skill-play count.
Pending choices and card definitions survive worker exchange; exact selection
previews and display-name invariance are checked.

A full-catalog upgraded Concentrate/Reflex/After Image interaction verifies
that the Energy reward and played-card Exhaust finish before queued discard
abilities resolve. Two discards grant 3 Energy and one later Block trigger,
while Reflex's two draws occur later in a selectable shared window. This uses
rulebook v2.30 p.12/p.18 printed-program-before-trigger timing and is an Elixir
behavior test, not a claim of matching inline Python callbacks. The fixture
comparisons without triggered abilities establish the stated reference parity.
