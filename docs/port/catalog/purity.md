# Purity

Module: `Spire.Content.BoardGame.Cards.Purity`. Uncommon colorless Skill,
cost 0. Choose up to 3 other hand cards to Exhaust (5 upgraded), then Exhaust
Purity. Zero selected cards is legal; an empty remaining hand skips the choice
but still Exhausts Purity. Colorless ownership has no character assignment in
the current registry; there is no identity-based resolver behavior.

Sources are Python `cards/purity.py` and inspected Java
`cards/BGColorless/BGPurity.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. They confirm cost, bounds, Exhaust
and upgrade; Java confirms colorless/uncommon metadata and delegates selection
to external `ExhaustAction` with optional-choice flags. The delegated action
implementation has not been independently inspected. Python legal actions
explicitly establish the minimum-zero subset behavior. Independent printed-card
verification remains pending.

`scripts.port_purity_fixtures` records eight actual Python hand scenarios over
both versions and other-hand sizes 0/1/3/6. Tests compare all 127 legal subsets,
including empty choices and both maximums, for exact hand/discard/Exhaust piles,
retained-copy memory and Energy. The played card is unavailable for selection
and only Exhausts during cleanup. Counts, serialized pending states/definitions,
exact choice previews and renaming invariance are checked.

A full-catalog Dark Embrace sequence Exhausts two physical Sentinel copies in
one selection. Each copy queues its own Energy ability and draw trigger in the
same batch; Purity's cleanup Exhaust queues a separate later draw. Tests resolve
both Energy abilities first, verify 4 Energy and all three draws, and preserve
the queue through serialization. The shared simultaneous transfer and normal
cleanup implement this behavior without special Purity code. Timing follows
rulebook v2.30 p.12/p.18; this interaction is an Elixir behavior check rather
than a Python inline-callback parity claim.
