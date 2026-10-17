"""Beggar; source: events/BGBeggar.java.

Pay 2 gold to remove one purgeable master-deck card, or leave. The mod
disables the paid option below 2 gold.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGBeggar", (
    EventOptionDefinition("pay_and_purge", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=2),
    EventOptionDefinition("leave"),
))
