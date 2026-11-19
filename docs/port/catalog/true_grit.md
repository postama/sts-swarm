# True Grit and upgrade

Module: `Spire.Content.BoardGame.Cards.TrueGrit`.
Keys: `BGTrue Grit` and `BGTrue Grit+`.
Common Ironclad Skill, cost 1. Base grants 1 Block; upgrade grants 2.
Both then require choosing one other hand card to Exhaust, doing as much as
possible if no eligible card remains. Neither variant uses random Exhaust.
The playing copy is outside hand while this decision occurs.

## Provenance and limits

Python `cards/true_grit.py` and pinned Java
`cards/BGRed/BGTrueGrit.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish the reference effects,
cost, classification, choice requirement and upgrade. The Java source uses the
chosen Exhaust action for both variants.

The Python source records printed Block targeting as any player; the Java
source targets self and marks any-player targeting as TODO. Elixir currently
grants Block to the sole player. Multiplayer recipient selection remains
unported. No independent printed base/upgrade card check was completed here.
Reference parity is not reported as authoritative printed verification.

## Verification

`scripts.port_true_grit_fixtures` runs actual Python legal actions and card
plays for 36 base/upgrade scenarios across 0/1/2 other hand cards,
0/1/3 starting Energy and 0/19 starting Block. Tests compare all legal selected
subsets, Energy and ordered hand/discard/Exhaust piles. Raw Python Block
results remain in the fixtures; Elixir uses the existing official player
Block-cap correction where the raw result exceeds 20.

The definition composes ordinary Block gain, a bounded public hand choice and
shared Exhaust movement. Serialization and renaming preserve the structure.
A multi-card interaction plays Dark Embrace, then True Grit, chooses Sentinel
for Exhaust, and verifies simultaneous Sentinel Energy/Dark Embrace draw
abilities. The draw sees True Grit only after its printed text and cleanup have
completed. This uses the actual catalog definitions and no entity-name dispatch.

Copy/replay behavior, chosen resolution order and multiplayer remain separate
ports. These tests establish supported execution, not learned transfer.
