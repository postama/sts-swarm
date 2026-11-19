# Combat-lifetime HP history

`CombatStats.hp_lost` accumulates an actor's actual HP loss this combat.
It is an HP quantity, distinct from damage attempted, current missing HP and
turn-lifetime count resources. `Quantity.combat_stat(actor, :hp_lost)` exposes
the shared numerical expression. A condition comparing it to zero represents
“lost HP this combat” without a card-specific flag.

The resource updates from the authoritative positive HP-loss event. Blocked
damage does not set it, damage-related HP loss is not counted twice, and direct
HP loss is included. Healing does not erase history. Turn reset preserves it;
new combat setup clears it. Actor histories remain separate and public.

Python's `player_lost_hp_this_combat` flag and its damage/direct-loss paths are
the reference for the boolean predicate used by catalog costs. The numeric
total additionally preserves magnitude rather than reducing all history to an
untyped bit. State schema 14 serializes the resource and validates nonnegative
HP quantities. It is derived from the same damage/Block/HP resolver used by
execution and action previews.

`scripts.port_combat_hp_fixtures` captures 18 Python damage/direct-loss cases
across Block 0/2/5 and requested amounts 0/1/3, followed by healing. Tests compare
actual loss, the reference predicate, current HP/Block, exact previews and
worker exchange. Additional tests verify cumulative loss, turn/new-combat
boundaries, actor isolation and no double counting.

Individual cost rules still require source evidence. This is not the complete
combat-history inventory or an end-of-combat cleanup implementation, and passing
these tests does not establish learned understanding.
