# Temporary per-copy Retain

`CardRetention` grants Retain to a physical copy currently in hand. It composes
with ordinary discard-to-hand movement in a chosen-card body; recovery and
retention do not need a combined operation or card-name dispatch. Repeated
grants are idempotent. Its structured mechanics preserve the owner, card binding
and expiry at `end_turn_discard`.

`Zones.retain_grants` is a canonical public set of hand-copy IDs, separate from
the immutable definition's Retain flag and `Zones.retained` (retained-last-turn
memory). The grant excludes its copy from discard choices, clears immediately
when that copy leaves hand, and expires when end-turn discard completes, before
enemy actions. Actually retained copies receive last-turn memory at that
boundary. A grant alone does not set that memory. Identical copies can differ.

Generated Ethereal abilities check for the grant at queue and resolution time.
An existing grant prevents the Ethereal ability from queuing; a grant resolved
later in the same end-turn window suppresses an already-queued exhaust. Other
printed end-turn abilities remain eligible. Inherent Retain alone still does
not override Ethereal.

## Sources and verification

The rulebook v2.30 pp.18 and 24 establishes ordinary Retain and forgetting
retention on leaving hand. Imported Meditate text requests recovering a
discarded copy and retaining it; the pinned Java `BGMeditate` delegates that
recovery to the external `MeditateAction`, whose implementation has not been
inspected. Python `MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN` marks the recovered hand
index; `_finish_end_turn` retains marked copies ahead of its Ethereal branch
and clears the grants after discard. **Temporary Retain's priority over
Ethereal is Python-derived, not verified against printed or official sources.**
The additional same-window late-grant guard is the compositional extension of
that priority to Elixir's existing selectable end-turn order.

`scripts.port_retain_grants_fixtures` captures 32 Python checkpoints with two
physical copies sharing one definition. Cases vary grants, inherent Retain,
Ethereal and prior-turn memory across two cleanup boundaries, resolving the
explicit Python end-turn text-order choice and pausing only the enemy phase.
Tests compare hand/discard/Exhaust, HP, grants and retention memory. Native
tests cover a serialized chosen recovery, idempotence, leaving/redrawing,
invalid copy markers, actor/card binding, late grants, end-turn text, exact
action preview and worker checkpoint continuation. These verify execution and
representation, not learned transfer.

Definition-trait filters remain immutable: a grant does not change
`CardFilter.flag(:retain)` or Sands of Time's existing trait count, matching
Python's `_outgoing_damage` calculation. This interaction has not received a
printed-source check. Chosen end-turn Retain, Retain-all, retention-driven
cost reductions and growing copy values remain separate unported mechanics.
The [Meditate conversion](catalog/meditate.md) composes this prerequisite with
recovery, stance change and the separately ported card-play restriction.
