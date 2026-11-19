# After Image Power

Module: `Spire.Content.BoardGame.Powers.AfterImage`.
One manual discard action grants Block equal to this Power's stacks, regardless
of how many cards that action discarded. Zero cards grant none; ordinary
end-turn discard and card cleanup do not count as manual discard actions.
This is the board-game reference behavior, not the video-game card-play trigger.

Python `powers/after_image.py` and pinned Java
`powers/BGAfterImagePower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` supply the rule. Java patches the
non-end-turn discard action and checks whether it actually discarded cards.
Independent printed verification remains pending.

`scripts.port_after_image_fixtures` records 18 actual Python Power cases across
1/2/3 stacks, 0/1/2 discarded cards and Block 0/19. Tests compare one deferred
ability per nonempty action, stack-scaled Block, hand/discard piles, exact
previews and worker exchange. Raw Python Block is retained beside the existing
official cap-20 correction where needed.
The [card port](after_image_card.md) separately verifies costs, physical
placement, upgrades and a stacked interaction with Prepared+.

The [Calculated Gamble port](calculated_gamble.md) records an interaction
discrepancy: Python omits the whole-hand discard-action trigger, while Elixir
uses the shared nonempty manual-action semantics. The localized wording
supports this interpretation; printed interaction confirmation remains pending.
