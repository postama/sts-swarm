"""Spore Cloud; source: powers/BGSporeCloudPower.java.

The source applies Vulnerable to the player on owner death unless combat ends.
Its TODO notes that multiplayer targeting should use the matching row.
"""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGSpore Cloud", (), (
    TriggeredEffect(Trigger.ENEMY_DEFEATED, 1.0, (
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
    ), scale_with_power_stacks=True, requires_other_living_enemy=True),
))
