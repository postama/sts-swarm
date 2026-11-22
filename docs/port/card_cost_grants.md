# Physical hand-copy cost grants

`CardCostGrant.new(owner, copy)` waives the cost of one physical hand copy;
`CardCostGrant.hand(owner)` snapshots all copies currently held. A card gaining
this grant costs zero, with an explicit X=0 action for an X-cost definition.
Newly drawn cards are unaffected. Catalog definitions stay immutable, so two
identical copies can have different effective costs.

`Zones.free_grants` is a visible, canonical subset of the hand. Leaving hand
for any reason removes the marker. End-turn discard completion clears markers
from retained copies as well. Manual and free play share hand removal, and
Power waivers retain their independent start-time consumption rules. Hidden draw
previews expose the public grants before stopping, without revealing later draw
identities. Worker exchange preserves both single-copy and hand-wide rules and
markers without changing development schema numbers.

The parameterized card-policy fixture generator compares Python's actual
`MAKE_CURRENT_HAND_FREE` behavior over 36 fixed/X and card-type scenarios.
Focused tests cover physical-copy identity, later draws, discard/recovery,
retention expiry, actor/card binding, previews, state independence and strict
serialization. Bullet Time's card values and source evidence belong in the
catalog table. This primitive does not claim other cards have cost-grant effects;
board-game Setup grants Energy and does not use this mechanic.

## Existing Bullet Time ambiguity

`known_gameplay_gaps.json` records that the correct board-game behavior when
a discounted card leaves and reenters the hand remains unverified. The imported
Bullet Time localization is absent, and the inspected written sources do not
resolve that case. The port preserves Python's departure-clears-grant convention
explicitly; tests of discard/recovery prove that convention, not official rule
verification. This is an existing unresolved limitation, not a newly invented
card effect. No Java source was consulted.
