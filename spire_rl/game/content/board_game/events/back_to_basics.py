"""Back to Basics; source: events/BGBackToBasics.java.

Choose one purgeable card to remove, or upgrade the first upgradable starter
Strike and first upgradable starter Defend in master-deck order.
"""

from ....definitions import (CardTag, Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGBack to Basics", (
    EventOptionDefinition("remove", (
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("upgrade_starters", (
        Effect(EffectType.UPGRADE_FIRST_MASTER_DECK_CARD, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
        Effect(EffectType.UPGRADE_FIRST_MASTER_DECK_CARD, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_DEFEND),
    )),
))
