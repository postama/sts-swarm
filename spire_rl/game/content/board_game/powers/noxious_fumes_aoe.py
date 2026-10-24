"""Upgraded Noxious Fumes; source: powers/BGNoxiousFumesAOEPower.java.

The printed power chooses any row; the pinned mod applies Poison to all enemies.
"""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGNoxiousFumesAOE", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.APPLY_POISON, 1, Target.CHOSEN_ENEMY_ROW),
    ), scale_with_power_stacks=True),
))
