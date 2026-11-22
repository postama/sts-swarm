# Conditional enemy and row choices

`ChooseEnemy` is a printed-text decision over living enemies or occupied rows.
It composes with existing conditions, effects and continuations, instead of
requiring a target before payment for every conditional branch. A definition
can request a target only in the branch that needs one. The engine does not
dispatch on card identity or infer choices from text.

Authority: rulebook v2.30 p.12 establishes paying before printed effects,
keeping the played copy outside hand/discard while those effects resolve,
making decisions in printed order and delaying triggered abilities. Page 14
defines row effects and Boss inclusion. Candidate enumeration follows Python's
living-enemy and occupied-row representative policy. Row choices use one
canonical living enemy anchor per occupied assigned row; the row effect then
includes the Boss through the shared selection rule. The anchor identifies
the row, not an extra single-target effect. Actor IDs determine only canonical
storage/representation of an equivalent row choice. Encounter row assignments,
including the Boss's assigned row, remain caller-provided topology; this is not
a new verification of every multiplayer or printed encounter arrangement.

The scoped `chosen_enemy` actor binding is distinct from ordinary `self` and
card-play `target` bindings. The choice body preserves it until selection;
outer actor and physical-copy references bind normally. Nested enemy choices
shadow the binding in their own bodies while preserving the outer continuation.
The same binding can identify a single enemy or anchor an `EnemySelection.row`.
No placeholder enemy is invented for an unselected or inactive branch.

Choices reuse the existing serializable pending-decision machinery. Bounds are
exactly one; candidates exclude defeated enemies. Enemy-row choices expose one
representative per occupied row. No living candidate skips the impossible
effect. The state records the spec, candidates, ordered continuation, private
catalog context, optional playing-card completion and end-turn causal flag.
Enemy and physical-card decisions can nest in either direction without losing
the original completion. Cleanup occurs once after all decisions finish;
queued abilities cannot overtake them.

`Choices.available/1` returns actor IDs for enemy decisions and physical-copy
lists for card decisions. `Choices.action_tag/1` distinguishes them. Combat
exposes `{:choose_enemy, actor_id}` and rejects a card-selection action while
an enemy decision is active. Public observations show the choice and candidate
IDs without catalog snapshots, hidden draw order or RNG. Choice previews use
the same continuation and stop before unknown draws after applying any public
selected effects. Decoding checks candidates against living actors and row
assignments, and rejects stale or malformed snapshots.

Rule schema 19, trigger 20, card/catalog 23, enemy-pattern 18, die-control 4 and
state 32 carry the decision grammar, Power maxima and hit bonuses. Combat-action 2
adds the enemy-choice tag. Base card-action 1 and combat envelope 4 retain their
shapes; the latter embeds explicitly versioned state and catalog envelopes.
Earlier versions are rejected rather than silently dropping the new behavior.

Focused tests verify conditional activation, payment before selection,
continued printed effects, delayed cleanup/reactions, nested binding scopes,
both enemy/card nesting orders, canonical row candidates, invalid/stale
choices, worker independence, combat actions, strict exchange and unknown-draw
previews. Named catalog replay evidence belongs with each subsequent card
conversion; this mechanic commit does not establish card-by-card printed
verification or full Python observation parity. Model training and learned
transfer are not claimed.
## Optional distinct-enemy decisions

`ChooseEnemy` also supports an explicit exclusion set, optional zero-or-one
selection, and an `if_none` program. Exclusions bind independently of the
choice's new chosen-enemy scope and must resolve to enemy actors. Excluded and
defeated actors never become candidates. Actor exclusions are restricted to
single-enemy choices rather than ambiguously modifying row membership.

Required choices keep their existing binary selection interface. Optional
choices use `[]` or `[enemy_id]`, exposed as structured combat actions and
preserved in worker exchange. If no eligible enemy exists, the interpreter
executes the fallback automatically without an empty decision. Both the
explicit decline path and that automatic fallback continue the parent's printed
text and physical-card cleanup. Preview uses the same branches.

This supplies Carve Reality's optional second enemy while collecting targets
before its two hits, as required by official v2.30 p.12's choose/resolve order.
The existing hit group then captures modifiers and removes Weak once for the
Attack and Vulnerable once per affected target (pp.14/24). The shared
`optional_other_fixtures` generator in
`scripts/port_hit_target_trigger_fixtures.py` accepts actual card definitions;
its generic probe verifies all legal target pairs in 36 source scenarios.
Native tests cover fallback, invalid/excluded choices, strict checkpoints,
worker exchange and the unchanged required-choice interface. Development
schema versions remain fixed.

Carve Reality applies that composition with three/four damage per selected
enemy. Its 72 actual source scenarios verify all pair outcomes and native tests
check that a first-target defeat does not consume Weak before the second hit,
Envenom waits for both hits and card cleanup, and Combat exposes serializable
decline/selection actions. Fresh printed numerical verification remains pending.
Regenerate both sets through the shared generator:

```sh
.venv/bin/python -m scripts.port_hit_target_trigger_fixtures --optional-other
.venv/bin/python -m scripts.port_hit_target_trigger_fixtures --card carve_reality
```
