# Resource retention at turn reset

The general reset on official rulebook v2.30 p.12 sets player Block to zero.
Imported `BoardGame:BGBarricade` explicitly replaces that reset with keeping
leftover Block, capped at twenty. Python's `GAIN_BARRICADE` sets
`player_barricade`, and `_start_turn` preserves Block when that flag is set.
Fresh printed-card verification remains pending; no Java source was consulted.

`Power.reset_retention` is a set of resources preserved at the owner's turn
reset. The currently supported resource is Block. Each mechanic node identifies
the reset timing and a typed live resource read: retaining Block keeps its current
amount, rather than an application-time snapshot or a stack-scaled quantity.
Multiple positive-stack sources combine by set membership. Removing the last
source restores the normal reset. Duration and stack policies remain independent.

The reset preserves only the resource selected by this policy. Energy and draw
locks still reset normally, and preserving Block does not gain Block or emit a
Block-gain event. Damage, cap enforcement, ordinary resource reads, and start-of-
turn abilities therefore use the same current actor resource. No actor-side
copy of the retained amount or entity-key dispatch is needed. The mechanics tree
and strict codec preserve timing, resource and amount on the development schema.

The shared combat fixture generator supplies 80 Python `_start_turn` boundaries,
with its subsequent draw phase mocked so RNG and unrelated effects are excluded.
Native tests verify source removal, independent sources, stacking, damage before
reset, pre-draw event ordering, no gain event, state independence, name invariance
and combat checkpoint exchange. Temporary one-reset retention and retention of
other resources have not been introduced by this primitive.

Barricade's Python state uses a boolean flag rather than a registered Power
definition. Elixir represents that persistent effect as a capped one-stack
Power carrying the shared reset policy. Actual Python fixture stacks (empty for
this effect) and the actual `player_barricade` flag are retained, alongside an
explicit expected Elixir Power mapping. This is a representation difference,
not an invented additional Python catalog entity. Physical Power cards remain
in play independently of the capped retention source. Native full-combat tests
verify two copies, three successive attacks/resets, cost upgrades and immediate
Block unchanged by application.
