"""Purification Shrine; source: events/BGPurificationShrine.java.

The cleanse option stays available when the deck has no eligible Curses,
matching the pinned source's current option behavior.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGPurificationShrine", (
    EventOptionDefinition("pray", (
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("cleanse", (
        Effect(EffectType.REMOVE_ALL_MASTER_DECK_CURSES, 0, Target.SELF),
    )),
    EventOptionDefinition("leave"),
))
