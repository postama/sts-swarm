# Damage and Block absorption

Authority: official rulebook v2.30, p.24 Block and Hit; p.13 death at zero HP.
The p.24 rendered page and extracted text were inspected. Each point of Block
prevents one damage, consumed before HP is reduced; player Block is bounded by
20. Numeric damage is distinct from a hit modified by Strength, Weak or
Vulnerable. This commit ports only unmodified damage and Block absorption.
Other base resource operations and [hit modifiers](hits.md) have separate ports.
Limited token pools, death cleanup and advanced defensive triggers remain pending.

Python reference: ordinary damage branch in `game/engine.py` (`_resolve`).
Current tests exhaust small HP/Block/damage ranges for both sides, compare
execution and preview, bound actual HP lost, and preserve original state.
Typed quantity expressions support resource reads, explicit unit conversion,
addition and scaling. Block-scaled damage uses ordinary damage resolution.

`uv run python -m scripts.port_damage_fixtures` generates 36 resource transition
fixtures through Python's actual `step/PlayCard` path. Elixir compares the
resulting target HP and Block. This establishes parity for the covered damage
primitive, not card-play costs, card zones or full action legality.

`State.observe/1` currently exposes only the public participant resources. No
full combat observations are claimed. The consequence map comes from the exact
operation and contains no RNG. This primitive has no chance outcomes or hidden
inputs. Full action previews must later pause/sample at hidden chance boundaries.

The model-facing mechanics map is lossless for the currently supported effect
and quantity forms; numeric values and units remain explicit. No neural model
or learned transfer claim is included. Full Python action replay parity remains
outstanding; these are resource-level tests, not complete combat comparisons.
