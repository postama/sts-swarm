"""Golden Shrine; source: events/BGGoldShrine.java.

The pinned mod presents Pray and Desecrate on the initial screen. Its Leave
branch has no corresponding dialog option, so it is not a playable choice.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGGolden Shrine", (
    EventOptionDefinition("pray", (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    )),
    EventOptionDefinition("desecrate", (
        Effect(EffectType.GAIN_GOLD, 7, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
))
