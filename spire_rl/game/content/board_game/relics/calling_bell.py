"""Calling Bell; source: relics/BGCallingBell.java.

The source offers three shared-deck relics, then draws a Curse after its reward
screen closes. The localization says to use the Bell immediately and discard it.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGCalling Bell", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS, 3, Target.SELF),
    )),
    TriggeredEffect(Trigger.RELIC_REWARDS_RESOLVED, 1.0, (
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
), consumed_on_equip=True, usable_as_payment=False)
