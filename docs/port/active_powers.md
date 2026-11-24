# Manually activated player Powers

Official rulebook v2.30 p.12 allows players to activate abilities during Play in
any order with their card plays. Imported Combust and Battle Hymn text specifies
once-per-turn damage. Python `UsePower`, `_activate_power`, and `EndTurn` are the
starting references for the shared usage and unused-activation behavior.

`Power.active` is a structured owner-scoped Trigger with a positive per-turn
limit and a `turn_end` fallback event. The installed active ability has one
stable usage slot, shared by manual activation and the automatic end-turn offer.
Manual use offers only that installed ability: it does not broadcast an end-turn
event, invoke other end-turn abilities, or count as a card play. It captures the
current Power stacks, reserves one use before any target decision, and resolves
through the ordinary reaction/Program interpreter. Conditional eligibility,
resolution guards, chance previews and suspended choices use the same path.

The usage counter belongs to the installed ability's slot. Adding stacks or
reapplying the same definition does not refresh it; the normal turn reset does.
No separate mutable Power-use state or entity-name behavior dispatch is needed.
Public Power observations include remaining uses, while the mechanics tree
preserves the active body, fallback timing, conditions and typed usage limit.
Combat exposes `{:activate_power, key}` only during Play, with no unresolved
choice or reaction; worker action/definition/state exchange preserves it without
changing the development schema numbers. Low-level activation functions expect
the caller to enforce the combat phase, as other low-level action helpers do.

## Physical-copy limitation

Combust, Battle Hymn and Mayhem currently merge physical copies into one
stack-scaled active ability and one shared per-turn usage slot. This preserves
the Python aggregation convention; it does not model each physical card's
independent activation. In particular, separate copies cannot be activated at
different times or on different targets, and a second copy played after manual
activation cannot use a fresh allowance that turn. Supporting independent
physical activations needs per-copy usage identity and effect binding while
preserving typed aggregate mechanics and deterministic reactions. This remains
a known gameplay gap; current stacked-effect tests do not establish physical
activation equivalence.

## Source qualifications

Python automatically uses an unused Combust/Battle Hymn activation when EndTurn
is submitted. The imported once-per-turn text and general written rules do not
explicitly establish that automatic fallback. This port preserves it as a
Python convention, not a freshly verified physical-card rule. Whether an unused
activation may instead be declined remains an unresolved written-source question.
No Java source was consulted. The fallback shares the ordinary end-turn ability
window, allowing the player to order it with other end-turn abilities under the
p.12 timing rule; Python invokes active fallbacks before its regular end-turn
continuation. This timing difference is intentional and separately qualified.

The parameterized shared generator checks 60 Python cases with one/two-use
limits, stacked effects, capped Energy and seeded state. Native tests cover
manual/end-turn allowance sharing, reapplication, fresh-turn reset, event-time
conditions, no fake broadcast, phase legality, previews, numerical mechanics,
renaming and strict worker round trips. Catalog-specific targets, modifiers and
other interactions require their own behavioral evidence.
