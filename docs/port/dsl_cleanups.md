# Pre-Subsystem-1 DSL cleanups

This implements the bounded cleanup request from the mechanics/encoder review.
The Codec envelope versions are unchanged during development; the payload grammar
has changed, so regenerate old serialized definitions rather than treating these
versions as a frozen compatibility contract.

## Shared representation

- `PowerChange.mechanics/1` omits Power keys, including in nested card mechanics.
  Codec adds identities recursively for worker exchange, including triggers,
  pending reactions, choice continuations and completion definitions.
- `Effect.target` accepts an actor target or `EnemySelection` for enemy resource
  operations. `EnemyEffect` is retired. Selected enemies change in one event
  window; scarce area Poison still stops previews at a chance boundary and uses
  random target order during execution.
- `Quantity.card_count(owner, zone, filter)` is a live typed count of public
  physical copies. Filtered evaluation requires catalog context; unfiltered
  evaluation does not. `Program.snapshot/2` captures the count only when needed
  across movement or a suspended choice. `snapshot_card_count/4` is retired.
  Flechettes, Impatience, Rage and Sands of Time read live quantities directly.
- `Card.play_condition` is a `Condition`, evaluated before payment/movement for
  both ordinary and automatic plays. Clash counts non-Attacks; Signature Move
  explicitly compares the Attack count with whether its source is in hand.
  There is no implicit exclusion of the source or synthetic hand state.
- Power policies are independent: `stacking: :add | :replace`,
  `duration: :combat | :end_turn`, and `restriction: nil | PowerRestriction.t()`.
  Restrictions express complete denial or a stack-backed card-play budget, with
  explicit spend, minimum and spending-exempt tags. Conclusion and Time Warp
  compose these policies. End-turn expiry and zero-budget persistence retain
  their previous timing. Other duration/restriction modes are not introduced.

## Canonical encodings and reference limits

Tantrum+ uses one damage amount repeated twice within the same hit group.
Choices with a literal maximum of one normalize to ordered timing; a single
transfer preserves the same event window and results as the previous simultaneous
path. Concentrate and Storm of Steel use the live hand count for their maximum.
Like Water has no artificial maximum; see [Power caps](power_caps.md) for the
intentional difference from the frozen Python reference above 999 stacks.

The imported English card strings support Tantrum's two hits and the two
"any number" discard effects, and list no Like Water stack maximum. They are
reference evidence, not fresh verification against printed cards or official
errata. Existing catalog provenance and printed-verification limitations remain.
No Java source was consulted for this cleanup.

Tests cover rename invariance, worker round trips, enemy rows/Boss/dead exclusions,
scarce Poison, live versus captured filtered counts, normal and automatic play
conditions, configurable policies, single-choice equivalence, hands larger than
99, and Like Water applications beyond 999. The existing deterministic Python
fixture suites continue to verify covered behavior; Like Water's deliberate
stack correction is asserted separately from its recorded Python result.

## Deferred to Goal 6

Observation projection (including reaction IDs/counters and set ordering),
`Consequence` extraction, and all remaining review P2/P3 items remain deferred.
Other unrequested P1 canonicalization and hook consolidation also remain open,
including `on_scry_discard`, conditional Block/event equivalence, counted-transfer
bindings, cast/scale ordering, and broader DrawControl/lifetime unification.
These correctness and representation checks are not evidence of learned transfer.
