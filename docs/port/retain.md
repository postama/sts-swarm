# Retain and per-copy play context

Authority: rulebook v2.30 pp.18 and 24. Retain keeps a card out of end-turn
discard, and cards forget retention once they leave hand. This is per physical
copy, not a property shared by all instances of a definition.

Card definitions carry an explicit Retain flag. End-turn discard choices omit
those cards; the remaining copies stay in hand and become the retained set.
The next draw adds the full normal draw count, rather than drawing only up to
that hand size. Retention markers are a canonical set of hand-copy IDs and
appear in public observations. Leaving hand uses one helper that clears the
copy's memory before it enters another zone.

Play-context quantities snapshot the selected copy's retained-last-turn value
before payment/placement. The quantity is a numeric 0/1 count with explicit
resource meaning. Definitions can compose it into ordinary damage/hits, Block,
cost expressions and conditions. The body retains that snapshot while resolving,
even though the copy has already left hand. A later redraw starts fresh.
No card-name dispatch or dedicated retained-damage operation is needed.

`scripts.port_retain_fixtures` generates five explicit post-setup Python
checkpoint replays with 35 transitions, including two physical copies of the
same mechanics, repeated retention, scaled hit bonuses, shuffles and redraws.
Tests compare hands/piles, retained identities, damage, Energy, round count,
face and RNG. Other tests verify drawing the full count, excluding retained
copies from discard choices, conditional costs per copy, serialized definitions
and memory loss when a triggered draw returns the played copy immediately.

Card/catalog version 2 introduced Retain; see [serialization](serialization.md)
for current versions. Core state version 7 includes retention markers.
Existing rules/conditions keep their compositional representation.
Older incompatible payloads are rejected explicitly.

Ethereal ordering is covered in [Ethereal](ethereal.md), and temporary per-copy
grants in [temporary Retain](retain_grants.md), with source limitations explicit.
Remaining: chosen end-turn retention, Retain-all, retention-based
cost reductions and growing card instances, copies/replays carrying original
play context, and the named card/power catalog. Tests establish execution and
representation preservation, not learned transfer.
