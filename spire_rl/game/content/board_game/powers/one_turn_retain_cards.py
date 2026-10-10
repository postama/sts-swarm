"""Runic Pyramid's one-turn Retain; source: powers/BGOneTurnRetainCardPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGOneTurnRetain Cards", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0,
                    (Effect(EffectType.GAIN_TEMP_RETAIN_ALL, 0, Target.SELF),)),
), expires_after_end_turn=True)
