# Heavy Blade

Module: `Spire.Content.BoardGame.Cards.HeavyBlade`
Keys: `BGHeavy Blade`, `BGHeavy Blade+`.

## Evidence

- **Base printed verification:** [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf) p.7 displays Heavy
  Blade with cost 2, a 3-damage hit, and each Strength adding 3 instead of 1.
  The rendered page was inspected directly.
- **Secondary implementation reference:** pinned
  `cards/BGRed/BGHeavyBlade.java`, commit
  `6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Constructor/upgrade methods
  confirm cost, common Ironclad classification, base damage, and multiplier
  increasing from 3 to 5.
- **Python reference:** `spire_rl/game/content/board_game/cards/heavy_blade.py`.
- **Upgrade printed verification:** pending. The upgrade is explicitly
  reference-derived, not claimed to have been checked against a printed image.

## Execution and representation

Both variants use an ordinary hit group. Its amount composes 3 base damage with
the extra Strength contribution; the ordinary hit supplies Strength once more,
giving total multipliers 3 and 5. The capped Strength resource never changes.
Weak, Vulnerable, cancellation, Block and Energy payment reuse shared rules.
The base links an explicit upgraded definition; keys never enter mechanic trees.

`scripts.port_heavy_blade_fixtures` generates 64 Python card-play comparisons
for both variants across Strength, Weak, Vulnerable and Block. Focused tests
compare resources, card placement and preview consequences, preserve Strength,
verify metadata/upgrade links and inspect the compositional quantity structure.

Broader incoming defenses, card/stance bonuses and run upgrades depend on their
shared mechanics being ported. Those interactions are not established by these
tests. The catalog-wide printed-card audit remains incomplete.
