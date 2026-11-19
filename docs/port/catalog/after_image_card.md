# After Image card

Module: `Spire.Content.BoardGame.Cards.AfterImage`. A rare Silent Power costing
1 energy, or 0 when upgraded. Both apply one stack of the shared
[After Image Power](after_image_power.md). Played copies remain in the Power
zone; their stacks combine into one ability that grants Block once per nonempty
manual discard action.

Sources are Python `cards/after_image.py` and Java
`cards/BGGreen/BGAfterImage.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Java confirms rarity, character,
costs and one-stack application. Independent printed-card verification remains
pending; Python/Java agreement is reference parity, not official verification.

`scripts.port_after_image_card_fixtures` records 12 actual Python play sequences:
base/upgraded cards, one/two played copies, and zero/one/two discarded cards.
Tests compare costs, physical Power placement, stacks, hand/discard locations
and Block. Exact play previews and catalog serialization use the same structured
definition. Renaming the card leaves its mechanics unchanged.

An additional Elixir interaction plays the base and upgrade, then Prepared+.
Its two-card discard counts as one action and queues one ability granting
2 Block. Physical Power cards remain distinct from the shared stacked ability,
and the queued state survives serialization. This interaction verifies the
ported timing and batch semantics; it is not claimed as a full Python replay.
