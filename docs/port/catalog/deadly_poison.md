# Deadly Poison

`Spire.Content.BoardGame.Cards.DeadlyPoison` registers `BGDeadlyPoison` and
`BGDeadlyPoison+`. Both are common Silent Skills targeting one living enemy
and applying one Poison token. The base costs one Energy; the upgrade costs
zero. The definition uses the shared typed application and physical Skill
lifecycle. It does not deal immediate damage or create an Attack fact.

Python `cards/deadly_poison.py`, imported English localization and pinned
`cards/BGGreen/BGDeadlyPoison.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on token amount, cost upgrade,
targeting and metadata. Independent printed-card verification remains pending.
The [shared Poison mechanic](../poison.md) supplies official global capacity,
persistence, Block bypass, end-turn timing and death cleanup.

`scripts.port_deadly_poison_fixtures` records 72 actual Python scenarios across
both variants, zero/one Energy, target and other-enemy Poison counts near the
shared cap, and two seeds. Tests compare legal plays, applications and a later
actual Poison callback: HP, Block, token counts, Energy, card/Attack counters,
physical piles and RNG. Exact play/callback previews and worker-state round
trips accompany those comparisons. Renaming preserves the mechanics tree.

Native cases verify that Poison on another enemy can occupy all thirty tokens,
that its death permits a later Deadly Poison to add a token, and that the card
does not immediately change HP or Block. End-turn lethal Poison then prevents
discard and enemy attacks while the played card has already completed normal
cleanup. This does not establish learned understanding, fresh printed-card
verification, complete catalog coverage, multiplayer component sharing or
general prevention/copy/replay behavior.
