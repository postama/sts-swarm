"""Transmogrifier; source: events/BGTransmogrifier.java.

The mod opens a card picker after either choice. The two-card choice gives its
Curse before the player selects cards to transform.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGTransmorgrifier", (
    EventOptionDefinition("transform_one", next_stage="choose_one"),
    EventOptionDefinition("transform_two_and_curse", (
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    ), next_stage="choose_two"),
    EventOptionDefinition("choose_one", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 1, Target.SELF),
    ), stage="choose_one"),
    EventOptionDefinition("choose_two", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 2, Target.SELF),
    ), stage="choose_two"),
))
