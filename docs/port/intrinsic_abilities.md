# Intrinsic card abilities

Card definitions now carry an `intrinsic` list of shared typed triggers.
Supported events are drawing this copy, exhausting this copy, and manually
discarding this copy, plus a hand copy's end-turn ability. The constructor makes the owner and source-copy filters
explicit and rejects global events, other-copy filters, and unbound enemy
targets. Ordered effects within one ability use a sequence; separate abilities
remain separate reactions. Abilities use the same quantities, conditions,
movement rules and interpreter as ordinary card text.

`CardAbilities.sync/3` binds templates to each physical copy present in the
owner's zones, using stable per-copy/ability-slot instance IDs. Combat construction
installs before opening draws; standalone card play installs before printed text
and cleanup. Direct resolver/movement users must install first. Refresh after
acquisition, removal or upgrading a copy. Refresh replaces future matches while
preserving queued snapshots, other sources' triggers and usage counters.
The slot's usage limits remain attached to the physical copy across an upgrade.
Card acquisition/upgrade combat actions remain unported.

Full worker state contains installed abilities, including dormant draw-pile
copies. Public observations omit dormant hidden-copy trigger definitions and
their usage counters. Once the copy enters hand its rules are observable.
Queued reactions describe an event that has already happened. Unknown-draw
previews stop before revealing which intrinsic ability will be drawn.

## Evidence

Rulebook v2.30 p.12 supplies the shared printed-text/triggered-ability boundary.
The [official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
remains authoritative. Python's `_draw`, `_exhaust_card` and
`_on_manual_discard` supply the implemented hook inventory. The pinned Java mod
uses per-card callbacks, including `BGSentinel.triggerOnExhaust` and
`BGReflex.triggerOnManualDiscard`. These references establish implementation
provenance; no individual printed card is newly verified by this mechanic port.

`scripts.port_intrinsic_fixtures` records 12 actual Python hook paths for
draw, Exhaust and manual discard, with different amounts and starting Block.
Tests compare final resources and ordered card zones. Synthetic hooks have
simple Block bodies; these comparisons establish basic hook outcomes, not
complete timing parity for arbitrary nested abilities.

Elixir defers intrinsic abilities through the reaction queue, preserving the
shared printed-text boundary. Python invokes some intrinsic callbacks inline.
Interactions whose inline timing changes a later printed effect require
individual official-source review and an explicit correction/parity test.
Focused tests additionally cover installation before opening draws and played
cleanup, distinct physical copies, end-turn/manual discard distinctions,
independent upgrade refresh, stale queued definitions, hidden observation
invariance, previews, renaming invariance and worker round trips.

## Remaining scope

Base [Ethereal and end-turn card abilities](ethereal.md) have a separate port.
Draw-result choices, on-draw classification
(such as eligible Status/Curse draws), purge/recovery restrictions and ongoing
Power abilities remain separate work. Existing shared triggers do not establish
that those catalog interactions are implemented.
