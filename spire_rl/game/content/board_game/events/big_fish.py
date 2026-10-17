"""Big Fish; source: events/BGBigFish.java.

Banana heals 2, Donut upgrades the first upgradable starter Strike, Box
draws a Curse before a random relic but obtains it after equip, and the
fourth option removes the first unupgraded starter Strike if available.
"""

from ....definitions import (CardTag, Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGBig Fish", (
    EventOptionDefinition("banana", (
        Effect(EffectType.HEAL, 2, Target.SELF),
    )),
    EventOptionDefinition("donut", (
        Effect(EffectType.UPGRADE_FIRST_MASTER_DECK_CARD, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
    )),
    EventOptionDefinition("box", (
        Effect(EffectType.DRAW_ROTATING_CURSE, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
        Effect(EffectType.OBTAIN_PENDING_CURSE, 1, Target.SELF),
    )),
    EventOptionDefinition("remove_strike", (
        Effect(EffectType.REMOVE_FIRST_TAGGED_CARD, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
    )),
))
