"""The Woman in Blue; source: events/BGWomanInBlue.java.

The mod charges 2 or 3 Gold for one or two potion rewards. Refusing the
offer costs 1 HP, bypassing Block.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGThe Woman in Blue", (
    EventOptionDefinition("buy_one", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
    ), min_gold=2),
    EventOptionDefinition("buy_two", (
        Effect(EffectType.LOSE_GOLD, 3, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_POTIONS, 2, Target.SELF),
    ), min_gold=3),
    EventOptionDefinition("leave", (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
    )),
))
