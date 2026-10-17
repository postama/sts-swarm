"""Golden Idol; source: events/BGGoldenIdolEvent.java.

Taking the relic reveals the next shared-deck relic, then the boulder deals
one normal damage after that relic is equipped.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGGolden Idol", (
    EventOptionDefinition("take", (
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 1, Target.SELF),
    )),
    EventOptionDefinition("leave"),
))
