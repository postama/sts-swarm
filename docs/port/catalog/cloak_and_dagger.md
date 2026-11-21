# Cloak and Dagger

`Spire.Content.BoardGame.Cards.CloakAndDagger` registers `BGCloakAndDagger` and
`BGCloakAndDagger+`. Both are common Silent Skills costing one Energy. The base
gains one Shiv; the upgrade gains two. Both then gain one Block and discard
their physical card. The definition composes ordinary Shiv gain and Block gain
in that order, with no card-name dispatch.

Python `cards/cloak_and_dagger.py`, imported English localization and pinned
`cards/BGGreen/BGCloakAndDagger.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on values, metadata and effect
order. Java queues Shiv gain before Block; its shared gain action inserts excess
decisions ahead of later queued actions. Independent printed-card verification
remains pending. The [shared Shiv rules](../shivs.md),
[Block cap](../block.md) and immediate combat-end behavior retain their official
rule authority.

Overflow suspends the card before its Block grant and physical cleanup. Each
excess gain can attack a living enemy or be skipped. Once all decisions finish,
the card gains Block unless an overflow Attack has ended combat. A lethal
overflow Attack still completes its Attack fact and card cleanup, clears stored
Shivs through the combat scheduler, and skips the later printed Block.

`scripts.port_cloak_and_dagger_fixtures` records 96 actual Python plays across
both variants, starting pools 0/4/5, use/skip overflow policies, Accuracy 0/2,
initial Block 0/20 and two seeds. Tests compare normalized settled counts,
resources, statuses, Attack/card counters, piles and RNG, then use a stored
token. Exact previews and serialized actions/combat are checked at each step.
Raw Python Block values remain in the fixtures: Python can exceed twenty and
resolves the later Block before overflow. Elixir explicitly tests the official
cap and immediate overflow timing instead of claiming parity at that boundary.

Native tests cover one-Energy affordability, upgrade-only token changes,
19-to-20 Block, lethal overflow before Block, mixed attack/skip decisions under
zero remaining Time Warp allowance, physical cleanup and name-invariant
mechanics. These checks do not establish learned understanding, complete Silent
coverage, multiplayer token sharing or potion/copy/replay behavior.
