# Separately selected hits in one Attack

`Spire.SelectedHits` holds a typed ordered list of hit amounts. The first target
is supplied by the card-play action; each later hit suspends for a new living
enemy choice. Target choices can return to a previously attacked enemy, and
newly defeated enemies disappear from later choices. The full printed program
and physical-card cleanup remain suspended until the last hit or immediate
combat victory.

All hit amounts and the attacker's Strength, stance, passive hit bonus and Weak
state are captured once on entry. Per-target Vulnerable is retained from that
target's first hit. Each hit uses the shared `Hits` resolver without intermediate
status cleanup. The final continuation removes one Weak token from the attacker
and one Vulnerable token from every affected target, using the same cleanup
path as ordinary grouped hits. This cleanup still runs after a lethal hit.
After cleanup the group emits one Attack HP-damage event per damaged target
with that target’s total HP lost. The model-facing continuation uses typed
quantities for those totals. Worker exchange preserves them alongside the
remaining hits and captured target relationships.

Official rulebook v2.30 pp.14/24 establishes the shared multi-hit modifiers and
once-per-Attack/per-target cleanup. Ragnarok's imported card text explicitly
permits a different target for every hit. The existing Python implementation
already resolves its older target-switch TODO against those written rules;
no Java source is consulted. Normal triggered abilities remain deferred until
all printed hits and card cleanup finish, following p.12.

The shared `selected_hit_fixtures` generator in
`scripts/port_hit_target_trigger_fixtures.py` accepts actual card definitions.
Its 192 default probe paths compare actual source transitions after every hit,
including switching away and back, Block, Weak/Vulnerable cancellation, Wrath,
death, target legality and controlled RNG. Raw Python discard/token state is
preserved beside official cleanup expectations. Native tests check captured
modifier persistence through exchanged/counterfactual states, strict typed
snapshot validation, lethal cleanup and physical-card completion. This is
behavioral evidence, not a claim of learned understanding.

Ragnarok's individually maintained definitions reuse this rule for five or six
one-damage hits at cost three. Another 192 actual-card paths verify both variants
after every hit. Native tests cover deferred Envenom, one completed Attack fact,
full combat action/preview exchange and removal of defeated candidates. The
printed numerical values still await fresh card verification.

Regenerate the probe and actual-card fixtures through the same generator:

```sh
.venv/bin/python -m scripts.port_hit_target_trigger_fixtures --selected-hits
.venv/bin/python -m scripts.port_hit_target_trigger_fixtures --selected-card ragnarok
```
