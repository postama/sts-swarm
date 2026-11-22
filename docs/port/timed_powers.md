# Independent timed Power callbacks

`Spire.TimedPower` composes the existing one-shot scheduler with a finite round
count, a structured Power callback, an activation policy, and an expiry program.
Instances do not merge by Power key. Each physical source can therefore expire
independently. The final callback finishes before expiry; any abilities it
triggers remain deferred under the ordinary card/ability interpreter.

The supported policies preserve Python's `APPLY_TIMED_POWER` behavior: activate
each tick, only on expiry, or on every tick except the final expiry. A tick is
the player's chosen resolution of that scheduled start/end-turn ability.
Post-draw start callbacks use the official v2.30 p.12 draw/die/ability sequence.
Callback guards must be composed inside the body so a failed condition does
not silently freeze the countdown. Passive stacked Power policies are excluded.

The current instance is a scheduled one-shot callback plus either a remaining
timed continuation or final expiry. Both are observable structured mechanics;
worker exchange also preserves Power identity. No codec schema version changes
are required during development. Timed callbacks do not enter the stacked
`state.powers` map; physical Power counts are represented by the Powers zone.

The parameterized `timed_callbacks` generator in
`scripts/port_triggered_power_fixtures.py` runs the actual Python timed resolver
for 60 scenarios covering independent durations, both event timings and all
three activation policies. Native tests cover physical-source Exhaust, chosen
resolution order, preview, serialization and unrelated-event exclusion.
This validates the shared countdown behavior, not individual printed values.

The same generator's `timed_card_callbacks` runs actual Wraith Form and
Devotion plays, then early-reset and post-draw callbacks for five rounds.
These fixtures omit the ordinary opening draw and Energy reset deliberately;
native combat tests separately cover that boundary for Wraith Form. Devotion
tests cover final draw before physical Exhaust and the later Feel No Pain
ability. Wraith Form's played round counts toward its protection duration;
Devotion's duration counts its future start-of-turn callbacks, following Python
and imported text. Fresh printed timing/value verification remains pending.

Physical-source expiry uses the typed `CardMove` reason `expiry`, restricted
to Powers-to-Exhaust cleanup. Like played-card cleanup, this still completes
after a lethal final callback; later ordinary effects stop at combat victory.
This matters for The Bomb and for a lethal mandatory draw callback. Native
coverage checks terminal cleanup and suppression of subsequent HP loss.

The Bomb reuses the same timed-card generator with end-turn callbacks, four
enemies, two HP levels, two Block levels and Attack modifiers. Its callback
uses ordinary non-Attack damage to **all enemies**, matching the imported
explicit wording rather than the area icon's chosen-row meaning. Native full
combat coverage confirms its third end-turn callback includes the played
round, and a lethal explosion prevents Burn or a later end-turn ability.

Regenerate with the existing environment (replace the name with `devotion`
or `timed_probe` and choose the corresponding output filename):

```sh
.venv/bin/python -m scripts.port_triggered_power_fixtures wraith_form --output elixir/test/fixtures/wraith_form.json
```
