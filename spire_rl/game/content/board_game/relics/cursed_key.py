"""Cursed Key; source: relics/BGCursedKey.java.

The source draws two random Curses when equipped and raises master Energy.
The localization expresses the latter as one Energy at each turn start.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition(
    "BGCursed Key", (
        TriggeredEffect(Trigger.EQUIP, 1.0, (
            Effect(EffectType.GAIN_RANDOM_CURSES, 2, Target.SELF),
        )),
    ),
    passive_effects=(Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),),
    usable_as_payment=False,
)
