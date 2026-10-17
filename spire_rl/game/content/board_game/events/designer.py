"""Designer; source: events/BGDesigner.java.

The active source choices cost 2, 3, or 5 gold for an upgrade, removal,
or removal followed by upgrade; refusing service loses 1 HP.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGDesigner", (
    EventOptionDefinition("adjustments", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=2, min_upgradable_cards=1),
    EventOptionDefinition("cleanup", (
        Effect(EffectType.LOSE_GOLD, 3, Target.SELF),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=3, min_master_deck_cards=1),
    EventOptionDefinition("full_service", (
        Effect(EffectType.LOSE_GOLD, 5, Target.SELF),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=5, min_upgradable_cards=1),
    EventOptionDefinition("punched", (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
    )),
))
