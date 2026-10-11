"""Devotion's temporary turn-start effect; source: powers/BGDevotionPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGDevotionPower", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    )),
), exhaust_source_on_expiry=True, remove_power_play_count_on_expiry=True)
