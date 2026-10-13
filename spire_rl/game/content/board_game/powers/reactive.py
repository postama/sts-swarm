"""Writhing Mass Reactive; source: powers/BGReactivePower.java.

The source queues SpaghettiRerollDieAction after a nonlethal, non-Thorns hit.
"""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGReactivePower", (), (
    TriggeredEffect(Trigger.ENEMY_NONLETHAL_NORMAL_HP_LOST, 1.0, (
        Effect(EffectType.REROLL_ENEMY_DIE, 0, Target.ENEMY),
    )),
), max_stacks=1)
