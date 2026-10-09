"""Echo Form; source: powers/BGEchoFormPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BoardGame:BGEchoFormPower", (
    Effect(EffectType.GAIN_ECHO_FORM, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.REFRESH_ECHO_FORM, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
