# Exhaust destinations

Authority: official reprint rulebook v2.30 p.24, Daze, Exhaust, and Status
entries (complete rendered page inspected). Exhausted ordinary cards remain in
a separate pile for the combat. Daze and Status cards return to their respective
piles when Exhausted. Python's `_exhaust_card` likewise omits definitions with
`purge_on_exhaust` from the Exhaust pile, while still invoking their Exhaust
callbacks and `CARD_EXHAUST` triggers.

`Card.exhaust_destination` distinguishes `:exhaust` from `:supply`. All requests
still use the shared Exhaust transfer and record one `card_exhausted` event.
The physical destination is resolved from the catalog before events are queued;
paid-card cleanup uses the already-bound card definition. Free-play completion,
single moves, simultaneous selected moves, and whole-zone transfers use the
same policy. No entity-key checks or after-the-fact removal callbacks are used.

Returned physical copies are recorded in `Zones.supply`, separately from the
player's combat piles. They cannot be targeted by ordinary Exhaust recovery,
do not enter reshuffles or Exhaust-pile counts, clear held-copy grants when
leaving hand, and do not install intrinsic abilities while in the supply.
Movement consequences retain the requested `to: :exhaust` and report the actual
`destination`. Public observations and worker checkpoints preserve the returned
copies without exposing hidden draw order. Bare movement primitives without a
catalog retain the ordinary destination; callers with catalog content must pass
it (or an explicitly bound `exhaust_destination` for cleanup).

Shared Ethereal fixtures exercise normal and supply destinations, printed
Retain, callbacks drawing new Ethereal/non-Ethereal cards, and cleanup before
the enemy turn. Focused native tests cover physical paid/free cleanup, Purity's
simultaneous chosen batch, Fiend Fire's snapshot hit count, Feel No Pain for
returned copies, and codec/preview consistency. Existing end-turn reaction
scheduling limitations remain documented in `reactions.md`.

This rule tracks copies returned from a combat. It does not yet implement a
finite shared Status supply or acquisition; those are separate mechanics. The
printed dual-sided Status card uses only the side specified by its source for
that combat. Separate Python Burn/Slimed/Void definitions remain distinct
reference variants and must not be described as interchangeable printed cards.

## Reference Status variants

The frozen inventory includes both `BGSlimed` (manual cost-one Exhaust, no draw
callback) and `BGVoidCard` (localized as Slimed, with mandatory immediate payment
on draw). Only the latter has a matching imported localization entry. Both are
preserved as reference definitions. The official rulebook describes the combined
Status card and its source-selected side but does not establish which edition
or variant supplies the additional mandatory-payment text. That printed variant
mapping remains unresolved; do not present both Python entities as independently
verified physical cards. No Java source was consulted.

Burn has one base definition in the frozen inventory, despite an imported upgrade
description. This port adds no upgraded Burn that the inventory does not contain.
