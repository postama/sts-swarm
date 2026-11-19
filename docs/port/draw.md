# Draw piles and hidden chance boundary

Authority: official rulebook v2.30 pp.6 and 12. Draw from the draw pile; when
empty and a draw is needed, shuffle the discard pile into it. The playing card
is set aside until its resolution completes. There is no maximum hand size.
Python `_draw` and `_shuffle_draw_pile` are secondary implementation references.

Zones store unique physical-copy IDs, not shared card-definition identities.
The last draw-pile item is the top, matching Python list ordering. Drawing
consumes the immutable RNG only for required reshuffles. Oversized requests
stop when no cards remain. Draw prevention leaves the state/RNG untouched.
`scripts.port_draw_fixtures` generates 36 Python helper comparisons for order,
zones and RNG, without card or shuffle triggers. Tests also verify the playing
card is excluded and physical-copy identity cannot appear in two zones.

Observations expose pile size, visible hand/discard/exhaust/playing/powers and
draw prevention, never hidden draw order or RNG. Actual resolution exposes the
drawn cards after drawing. Previews stop before the first unknown draw and
return `status: :requires_chance`, its mechanics, and only the deterministic
prefix's observation/trace. Later effects are not executed or presented as
known consequences. Nested conditions and repeats honor the same boundary.
This conservative preview also stops at draws whose identities might later be
known through Scry. Explicit [known top prefixes](draw_knowledge.md) now support
exact and mixed-prefix previews; Scry and chance sampling remain pending.

This ports the base draw primitive. On-draw/shuffle triggers, pending target
choices, Scry, card-definition lookup, full legal actions, multiplayer hand
visibility and full combat replay parity remain outstanding. The current
observation contract is single-player, as documented in the port scope.
