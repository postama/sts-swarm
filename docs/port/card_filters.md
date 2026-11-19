# Public-card eligibility

`CardFilter` provides shared kind and boolean-trait predicates, composed with
all/any/not. Supported traits include playability, Retain, Ethereal,
contains-Strike and recovery eligibility. Predicates read immutable card
definitions; they never compare entity names. Numerical choice bounds remain
typed counts. Cost-based filters require their own live-cost semantics and
are not inferred from a printed base cost.

`Card.recoverable_from_exhaust` defaults to true and is preserved in mechanics
and worker exchange. It does not globally forbid movement: a recovery effect
explicitly chooses whether to use that eligibility filter. Python's
`RETURN_CHOSEN_EXHAUST_TO_HAND` and `recoverable_from_exhaust` are the reference
for this trait; per-entity rule authority remains in each catalog evidence file.

Filtered choices evaluate only copies in the requested public hand/discard/
Exhaust zone. Minimum/maximum counts clamp after filtering. An empty eligible
set skips the impossible effect. The catalog is passed as private interpreter
context and frozen with a suspended choice so later filtered steps can resume
on an independent worker. Definitions remain separate from mutable game
resources. Public observations expose the filter and eligible public copies,
not the private catalog. Draw-zone selection remains unsupported.

Card play and combat pass their catalog context automatically. Standalone
`Program.run/3` and reaction users provide `catalog: catalog` when a filtered
choice is possible. Missing context raises rather than silently accepting every
copy. Pending worker decoding recomputes eligibility and rejects invented
candidates or mismatched bounds.

Tests cover compound predicates, renamed definitions, eligibility before count
clamping, missing context, excluded-copy rejection, nested continuations with
frozen context, codec round trips and observation invariance when hidden catalog
entries differ. These verify execution and information boundaries, not learned
generalization or a completed printed-card audit.
