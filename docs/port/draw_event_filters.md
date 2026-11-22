# Card-trait filters on draw events

Imported Evolve text and the repository's recorded printed correction restrict
its draws to Daze, Burn and Slimed. Fire Breathing additionally accepts Curses.
Python `_matches_drawn_card` combines its allowed kinds and tags by union; a
matching card triggers once even when it matches both criteria. Generic Status
option cards without the board-game-status tag are excluded.

`Trigger.card_filter` applies the shared `CardFilter` tree to immutable event-
time traits. `CardFilter.tag/1` complements existing kind, flag, conjunction,
union and negation filters. Actor, role, physical-copy and trait filters combine
conjunctively before conditions and usage reservations. Missing trait data cannot
match a filtered trigger; an absent filter preserves ordinary event behavior.

Catalog-backed draws capture kind, tags and supported immutable flags from the
source definition, after mandatory callbacks but before queuing the draw event.
The snapshot does not include an executable body or a definition ID. A Void card
returned immediately to supply still supplies its source traits; later movement
or definition changes cannot change whether that past event matched. Queued
abilities already contain their captured bodies, so worker serialization does
not need a mutable catalog lookup to re-evaluate past eligibility.

Only draw currently publishes these traits. Low-level draw calls require their
catalog to support filtered content triggers; a manually constructed event can
supply a validated Card with `Event.with_card_definition/2`. Bare events still
work for unfiltered abilities. No Java source was consulted. Fresh physical-card
checks remain pending where indicated in the catalog table.

The shared triggered-Power generator compares all 40 kind/tag combinations and
missing-card cases against the actual Python predicate. Native tests verify
matching-only usage reservations, combined owner/copy filters, strict codecs,
mandatory payment before eligibility, and exact known-draw preview. These are
simulator and representation checks, not evidence of learned generalization.

## Printed draw completion

Python's Fire Breathing callback can pause a multi-card draw for its chosen-row
target. The official p.12 rule instead finishes the played card's printed text
before triggered abilities take effect (see `reactions.md`). Elixir therefore
finishes those draws and parent cleanup before offering Fire Breathing targets.
This is an intentional timing correction, consistent with the existing shared
deferred interpreter. Evolve's Python `defer_to_action_end` already supports
that separation. Callback-only source fixtures test eligibility, quantities and
target effects independently; native combined tests establish printed completion
and selectable ability order. Fresh physical-card verification remains pending.

## Opening draws and die priority

Combat opening draws now use the same catalog-backed Program path as card draws.
This is required for both mandatory draw callbacks and captured source traits.
Previously the execution path used a bare Resolver call, so it could miss those
content behaviors even though the preview path had a catalog.

Official rulebook v2.30 p.12 places the opening draw before the die roll, and
requires die-changing abilities before other abilities resolve. Ordinary
reactions recorded by that draw therefore remain queued while Combat advances
through roll, modification and lock. Combat exposes die controls during that
window, then offers the queued abilities after lock. Their captured event windows
and resource conditions remain intact. Mandatory printed immediate callbacks,
such as Void's payment, still execute within the draw itself. The existing
explicit before-draw exception window is handled separately.

Focused full-combat tests use opening Dazed/Void draws with Evolve, Feel No Pain,
a die-selection control and a later start-turn Miracle grant. They verify
immediate Energy payment and supply return, no premature ability effects,
automatic lock when there is no control, worker checkpoints during modification,
and a preview that stops before the hidden die outcome.
