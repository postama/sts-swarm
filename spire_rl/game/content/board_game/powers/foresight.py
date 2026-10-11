"""Foresight's turn-start Scry; source: powers/BGForesightPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGForesightPower", (), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.SCRY, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
