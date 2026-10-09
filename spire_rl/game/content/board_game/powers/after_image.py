"""After Image; source: powers/BGAfterImagePower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BoardGame:BGAfterImagePower", (), (
    TriggeredEffect(Trigger.DISCARD_ACTION, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
