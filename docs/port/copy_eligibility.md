# Copy and replay eligibility

Card definitions carry three explicit boolean traits from Python:
`copyable`, `replayable`, and `copyable_by_history`. They are visible in card
mechanics and immutable card traits, available through ordinary CardFilter
composition, and preserved by worker serialization without a development
schema version change.

`CardFilter.replay_eligible` requires an Attack or Skill that is both copyable
and replayable. `CardFilter.history_copy_eligible` requires an Attack or Skill
that is copyable or has the explicit history exception; matching its copying-player current
cost is a separate operation. These preserve Python's `_can_play_twice` and
`_last_copyable_card_at_cost` eligibility. Neither predicate grants play
permission or bypasses play conditions. The distinctions matter for Burst,
Double Tap and the source Shiv surrogate; their definitions and execution
remain separate catalog work.

Official v2.30 p.19 establishes separate free copies, inherited X, separate
targets/modifiers, no copying copies, and one multiplication effect per card.
The traits are prerequisites for the [copy execution primitive](card_copies.md).
[History storage and lookup](card_history.md) are implemented; [replay grants](card_replays.md) now consume
one matching source per original. The source history exception is a mod surrogate convention and is
not presented as an additional printed physical Shiv card.

The shared `eligibility_fixtures` function in
`scripts/port_card_policy_fixtures.py` runs the actual source predicates and
history query for 80 combinations of kind and boolean traits, including
unplayable definitions. Native tests verify both predicates, independent play
permission, typed scoped-card observations, identity-free mechanics, malformed
metadata and definition/rule worker exchange. They establish representation
and predicate behavior, not learned understanding or copy execution.

```sh
python -m scripts.port_card_policy_fixtures --eligibility --output elixir/test/fixtures/copy_eligibility.json
```
