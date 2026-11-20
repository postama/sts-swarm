# Wallop

Module: `Spire.Content.BoardGame.Cards.Wallop`. Uncommon Watcher Attack,
cost 2, hit for 2 (3 upgraded), then gain Block equal to the enemy HP actually
lost, subject to the player Block cap. This is the Python reference's behavior;
an independent printed ruling for overkill has not been established.

Python `cards/wallop.py` sets `gain_block_equal_enemy_hp_lost`, and the engine
grants `actual_hp_lost`, excluding enemy Block and damage beyond remaining HP.
Imported localization describes Block equal to unblocked damage. Inspected
pinned `BGPurple/BGWallop.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms cost, base/upgrade damage,
rarity and character, but delegates resolution to external `WallopAction`, which
was not inspected. The mod wrapper alone does not establish its overkill
calculation. Independent printed-card checks and an authoritative overkill
clarification remain pending. Video-game behavior is not treated as authority.
Shared timing, immediate victory, stance modifiers and Block cap follow official
rulebook v2.30 pp.12/13/17/24.

The definition snapshots the target's current HP, resolves an ordinary hit,
then subtracts current HP from the saved HP and interprets that difference as
Block. It uses existing typed snapshots, subtraction, hits and gain Block;
there is no Wallop opcode or second damage formula. Shield absorption, hit
modifiers and remaining-HP clamping all come from the ordinary hit resolver.
Deferred reactions cannot heal the target before the printed Block is computed.

768 actual Python plays cover both variants, stances, Strength/Weak/Vulnerable,
enemy Block, existing player Block, affordability, low remaining HP, overkill,
other living enemies and controlled seeds. They compare legal plays, resources,
zones, RNG, previews and exchange. Fixtures retain raw Python Block beside
official cap corrections. Python grants Block after final-enemy defeat; Elixir
follows immediate victory and skips the remaining printed grant. A living
second enemy permits normal completion, including a grant capped by the
defeated target's actual HP loss.

Tests verify requested Block equals the hit's HP-loss consequence, even when
actual gained Block is smaller at the cap. A queued enemy heal restores HP
only after Wallop's grant and cleanup, leaving that Block unchanged. A full
Crescendo/Wallop/Body Slam turn verifies that modified HP loss becomes Block,
then later attack damage, and subsequently absorbs Wrath damage before an enemy
hit. Renaming and definition round trips preserve the shared expression.
No new simulator grammar is needed. Passive Block modifiers, damage-prevention
Powers, copy/replay and end-of-combat cleanup remain outside this coverage;
overkill expectations retain their reference-only status. No learned transfer
is claimed.
