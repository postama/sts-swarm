"""Tomb of Lord Red Mask; source: events/BGTombRedMask.java.

Pay all held Gold for a non-boss relic, wear Red Mask for 6 Gold when owned,
or leave. The mod's common-tier request draws from the shared relic deck.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..relics.red_mask import RELIC as RED_MASK


EVENT = EventDefinition("BGTombRedMask", (
    EventOptionDefinition("pay", (
        Effect(EffectType.LOSE_ALL_GOLD, 0, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    )),
    EventOptionDefinition("wear_mask", (
        Effect(EffectType.GAIN_GOLD, 6, Target.SELF),
    ), required_relic=RED_MASK),
    EventOptionDefinition("leave"),
))
