"""Living Wall; source: events/BGLivingWall.java.

Forget removes a chosen purgeable card, Change transforms a chosen
transformable card, and Grow upgrades a chosen upgradable card.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGLiving Wall", (
    EventOptionDefinition("forget", (
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("change", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("grow", (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_upgradable_cards=1),
))
