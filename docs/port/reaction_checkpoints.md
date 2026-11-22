# Explicit reaction checkpoints

Python's `_advance_draw_discard_choices` implements separate draw-one/discard-one
pairs. `_on_manual_discard` runs a discarded Reflex's draw and other discard
callbacks before `_advance_draw_discard_choices` begins the next pair. A single
large draw followed by a large discard changes both the available choices and
which physical cards can be redrawn. An uninterrupted repeat in Elixir likewise
would offer the next choice before those callbacks had resolved.

`Program.reaction_checkpoint/0` is an explicit boundary, used only when the
structured rule requires reactions before later work. It waits for all pending
abilities and choices, retaining the ordered continuation, catalog and combat
mode as immutable worker state. Nested boundaries resume their inner continuation
first. Ordinary sequences, card text and existing reaction windows keep their
current behavior unless a definition includes this boundary. The model-facing
rule states what it waits for, and public state includes the remaining structured
work without the internal catalog or hidden draw order.

Choice and reaction entry points resume eligible continuations automatically.
Physical card cleanup waits with its printed continuation; a card remains in
`playing` across the boundary. Terminal outcomes skip remaining effects but
still finish that parent, including Status returns to supply. Pending reaction
snapshots remain selectable through the existing earliest-window policy. New
cards, active Powers and turn reset are unavailable while the explicit work is
suspended. Development schema numbers remain unchanged.

The shared pair fixture generator exercises 216 Python sequences with one to
three repetitions, available/empty draw piles, draw locks, seeds, alternative
choices, Reflex, and After Image near the Block cap. Native tests check every
intermediate choice after draining its callbacks, nested continuations, ordinary
and supply cleanup, immediate defeat, exact known previews, hidden chance
boundaries, state independence and worker round trips.

This boundary preserves Python's implemented pair behavior. The imported Tools
of the Trade text is one draw followed by one discard; it does not explicitly
settle the ordering of all abilities caused by stacked copies. The port retains
the reference's callback-before-next-pair interpretation. Fresh printed-card or
official clarification of that stacked interaction remains pending. The general
nested reaction-window questions in `reactions.md` remain separate; this explicit
boundary does not silently change every source's scheduling policy. No Java
source was consulted.
