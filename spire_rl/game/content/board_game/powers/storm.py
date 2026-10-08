"""Storm; source: powers/BGStormPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect
from ..orbs import LIGHTNING


POWER = PowerDefinition("BGStormPower", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING),
    ), scale_with_power_stacks=True),
))
