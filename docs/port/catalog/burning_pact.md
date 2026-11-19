# Burning Pact

Module: `Spire.Content.BoardGame.Cards.BurningPact`. Uncommon Ironclad Skill,
cost 1. Choose one other hand card to Exhaust, then draw 2 cards (3 upgraded).
An empty remaining hand skips the choice and still draws. Burning Pact stays
outside the hand and discard until the printed sequence finishes, then enters
discard rather than Exhaust.

Sources are Python `cards/burning_pact.py` and pinned Java
`cards/BGRed/BGBurningPact.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. They agree on cost, chosen Exhaust,
draw counts and ordering; Java confirms character and rarity. Independent
printed-card verification remains pending. The definition composes existing
choice, physical movement, ordered sequence and draw rules.

`scripts.port_burning_pact_fixtures` records 72 actual Python scenarios with
every legal selection: both variants, zero/one/two other hand cards,
zero/one/four draw cards, blocked/unblocked draws and two RNG seeds. A separate
discard copy exercises reshuffling. Tests compare exact piles, Energy,
retained-copy memory and RNG. They also verify exhausted-copy counts,
pending-state and definition exchange, and renaming invariance. Unknown-draw
previews preserve the already chosen Exhaust before stopping for chance.

A full-catalog interaction plays Dark Embrace, then Burning Pact choosing
Sentinel. The choice offers only the original hand copies. Both printed draws
complete before Sentinel's Energy and Dark Embrace's draw abilities resolve;
the player can choose their order. Rulebook v2.30 p.12 and p.18 establishes
printed-program-before-trigger timing. The test checks the intermediate and
final resources, physical zones, exact known-draw previews, and serialized
choice completion. This interaction verifies the Elixir timing rule rather
than claiming Python interaction parity. Printed values and broader catalog
interactions remain part of the final audit.
