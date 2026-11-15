"""Like Water; source: powers/BGLikeWaterPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Stance,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGLikeWaterPower", (), (
    TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True, requires_stance=Stance.CALM),
), max_stacks=999)
