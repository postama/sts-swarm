"""Sensory Stone; source: events/BGSensoryStone.java.

One memory grants one colorless card reward. The second grants two separate
rewards and costs 2 HP, which bypasses Block. The shuffled memory text has
no gameplay effect.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGSensoryStone", (
    EventOptionDefinition("one_memory", (
        Effect(EffectType.OFFER_COLORLESS_CARD_PACKS, 1, Target.SELF),
    )),
    EventOptionDefinition("two_memories", (
        Effect(EffectType.OFFER_COLORLESS_CARD_PACKS, 2, Target.SELF),
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
    )),
))
