"""World of Goop; source: events/BGWorldOfGoop.java.

Gather Gold takes 2 normal damage before gaining 3 Gold. Gain Relic draws
and equips a random relic before gaining one Curse. Leave loses up to 1 Gold.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGWorldOfGoop", (
    EventOptionDefinition("gather_gold", (
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 2, Target.SELF),
        Effect(EffectType.GAIN_GOLD, 3, Target.SELF),
    )),
    EventOptionDefinition("gain_relic", (
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
    EventOptionDefinition("leave", (
        Effect(EffectType.LOSE_GOLD_UP_TO, 1, Target.SELF),
    )),
))
