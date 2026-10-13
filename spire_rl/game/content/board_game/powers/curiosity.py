"""Curiosity; source: powers/BGCuriosityPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)
from .uncapped_strength import POWER as UNCAPPED_STRENGTH


POWER = PowerDefinition("BGCuriosityPower", (), (
    TriggeredEffect(Trigger.POWER_CARD_PLAYED, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
               power=UNCAPPED_STRENGTH),
    ), scale_with_power_stacks=True),
))
