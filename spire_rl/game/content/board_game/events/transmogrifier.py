"""Transmogrifier; source: events/BGTransmogrifier.java.

The mod's two choices transform one chosen card or transform two chosen cards
and draw one Curse from the physical Curse deck.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGTransmorgrifier", (
    EventOptionDefinition("transform_one", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("transform_two_and_curse", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 2, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
))
