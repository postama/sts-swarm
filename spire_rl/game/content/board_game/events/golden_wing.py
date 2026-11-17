"""Golden Wing; source: events/BGGoldenWing.java.

Its initial screen offers taking 2 normal damage and purging one chosen card, or
gaining 2 gold. The mod's later screens only complete these choices.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGGolden Wing", (
    EventOptionDefinition("purge", (
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 2, Target.SELF),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("gold", (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    )),
))
