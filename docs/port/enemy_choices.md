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

Rule schema 18, trigger 19, card/catalog 22, enemy-pattern 17, die-control 4 and
state 31 carry the actor-binding/decision grammar and explicit Power maxima. Combat-action 2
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
