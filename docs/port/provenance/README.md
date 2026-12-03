# Frozen Python catalog provenance

The Python definitions were based on the pinned
[`StSBoardGameMod`](https://github.com/LuaViper/StSBoardGameMod) source commit
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Each playable item is
kept in its own file and should be committed separately with a behavior test. Cards,
relics, enemies, potions, powers, orbs, and run events have separate registries. Upgraded card variants
are registered under their own keys ending in `+`.

Named enemy groups in the Python reference live in `encounters/`; they combine individual enemy
definitions, row positions, and the encounter reward table. All 64 gameplay
groups registered by the pinned mod have playable definitions. Its remaining
`BoardGame:TestEnemy` registration is a diagnostic use of the video game's Jaw
Worm and is tracked separately in `source_triage.json`.

The other imported localization records are reference assets, not playable
definitions. Many omit costs, HP, timing, targeting, and stateful behavior;
their Java implementations need individual conversion and tests. The
prototype examples in the parent `content` package are separate.

`source_inventory.json` records every Java file under the pinned source's
card, relic, potion, monster, power, orb, event, and Neow directories, plus its 65
`addMonster` encounter registrations. From the Python reference checkout, run
`uv run python -m scripts.catalog_coverage` to see which
source files have a cited module in the playable registry; add `--missing` to
list pending files and encounter keys. `source_triage.json` records conservative
classifications for support, disabled, and shared-mechanic files and diagnostic
encounters. Its `partial` entries cite code that implements part of a source
file while keeping that file pending. Use `--all-unmapped` to see the raw
inventory gaps.
A cited or triaged file is an accounting entry, not proof that every gameplay
interaction is implemented. Review source and behavioral tests before calling
an entity complete. [The preserved gameplay-gap record](../known_gameplay_gaps.json) lists identified gaps in
already cited modules; its list is not an exhaustive completion audit.
`behavior_verification.json` is a deliberately curated list of source files
whose gameplay has been reviewed against specific behavioral tests. The
coverage report validates those test references and counts them separately
from registered modules. An absent review entry means unreviewed, not
necessarily unimplemented; adding a test file alone does not add an entry.

`BGNeowRoom.java` is a video-game room patch that opens the Neow event, not a
board-game map room or enemy. `BGNeowBossChest.java` is a Quick Start boss
relic offer helper, not a boss. Both are classified by their behavior rather
than counted as board-game entities.

The pinned Neow event also calls video-game Daily Climb modifiers, including
Draft, Sealed Deck, and Specialized. The [board-game rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
lists its printed Daily Climb modifiers on page 21 without those three. Source
branches for them remain tracked as mod behavior, not evidence of printed
board-game rules.

The orb inventory includes `DefaultOrb.java`, an unreferenced template in the
pinned mod. It is tracked as an unmapped source file rather than a playable orb.
