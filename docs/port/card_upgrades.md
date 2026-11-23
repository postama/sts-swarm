# Explicit card metadata and upgrades

Definitions carry optional rarity and character, a canonical semantic-tag set,
an explicit contains-Strike flag and an optional one-level upgrade definition.
These values are supplied from evidence, never inferred from display names.
The mechanics tree includes the upgraded behavior and numerical cost but excludes
both base and upgrade identity keys. Choosing the final neural feature mix
remains experimental; this is representation preservation, not learning evidence.

`Catalog.upgrade_copy/2` changes one physical copy's definition mapping while
preserving the copy ID and all other mappings. Both definitions must be
registered, and a registry entry cannot disagree with its embedded upgrade.
No second upgrade is allowed without an explicit definition. Zones and per-copy
memory are separate from this definition transition.

Python references: immutable `CardDefinition.upgrade/upgraded`, `CardRarity`
and `CardTag`. Source metadata remains entity-specific and must be checked
when each catalog module is converted. Tests verify numerical behavior before
and after an upgrade, one-copy isolation, legal affordability, full codec
round-trips, identity invariance and invalid registry relationships.

Card/catalog metadata and nested state records use the same fixed
[development schema](serialization.md). Incompatible payloads are rejected. Run/campfire/reward upgrade
eligibility and actual named catalog entries remain separate work.
