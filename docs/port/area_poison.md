# Area Poison and scarce allocation

`EnemyEffect.new(selection, :apply_poison, amount)` applies a typed Poison
amount to a captured living-enemy set. It reuses all-enemy and chosen-row-plus-
Boss selectors. The Boss appears once. Ordinary Poison resolution enforces the
thirty-token shared capacity, installs the derived end-turn ability and emits
only actual positive additions. Reactions share one event window after all
members change. Quantity expressions are evaluated before any member changes.

The official rulebook v2.30 establishes the global capacity and area targeting;
the inspected text did not resolve how to distribute a scarce supply among
simultaneous recipients. On 2026-11-21 the user selected left-to-right allocation
if physical positions exist, random allocation otherwise. Enemy layout currently
has rows and a Boss but no left-to-right positions. This port implements the
random convention, not a claim of official clarification.

If the requested total exceeds a positive remaining supply and multiple living
targets are eligible, shuffle the canonical target set with the controlled RNG.
Apply each full requested amount in that order, capping at remaining capacity.
For three targets requesting two tokens with three available, additions are
two, one and zero in sampled order. This samples target priority, not individual
tokens or all possible token distributions. Fully supplied, empty-pool, zero-
amount and single-target cases do not consume randomness.

The mechanics tree explicitly names `random_target_order`, as do public Poison
rules. Strict exchange requires that convention and rejects substitutions.
An execution trace records the realized order and actual additions. Previews
stop before sampling and expose only the selection, requested amount and public
remaining capacity. Earlier deterministic effects remain in the known prefix;
later printed effects wait beyond the chance boundary. No hidden RNG state or
sampled future priority is exposed to the model.

Canonical IDs make replay independent of map traversal. Every member has equal
probability of each priority position; IDs are not a gameplay priority. Renaming
IDs can change the coupling of a fixed random stream to physical members, while
preserving the distribution. No left-to-right position is inferred from IDs.

`scripts.port_area_poison_fixtures` compares 48 actual Python area callbacks
without scarcity: row/all scope, living/dead members, Boss inclusion, amounts,
existing pool and seeds. Scarce cases intentionally do not claim Python parity;
the Python reference can exhaust the pool in its stored enemy order. Native
tests cover capacity conservation, partial grants, all possible first recipients
across seeds, deterministic worker replay, map traversal, no-op RNG preservation,
chance-safe previews, simultaneous positive facts and strict serialized policy.
Named area-producing cards and Powers require their own catalog conversions.
