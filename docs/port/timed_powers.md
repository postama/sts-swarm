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
