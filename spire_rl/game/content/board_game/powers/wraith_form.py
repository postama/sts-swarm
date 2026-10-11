"""Wraith Form's timed renewal; source: powers/BGWraithFormPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)
from .invincible_player import POWER as INVINCIBLE_PLAYER


POWER = PowerDefinition("BGWraithFormPower", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=INVINCIBLE_PLAYER),
    )),
), exhaust_source_on_expiry=True, remove_power_play_count_on_expiry=True,
    skip_final_timed_trigger=True)
