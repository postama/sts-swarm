"""Temporary Retain; source: powers/BGTemporaryRetainCardsPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGTemporaryRetainCardsPower", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0,
                    (Effect(EffectType.GAIN_TEMP_CHOSEN_RETAIN, 1, Target.SELF),),
                    scale_with_power_stacks=True),
), expires_after_end_turn=True)
