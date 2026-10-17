"""Upgrade Shrine; source: events/BGUpgradeShrine.java.

Pray upgrades one chosen card when one is available. Sacrifice loses 2 HP and
upgrades up to two randomly chosen upgradable cards from the master deck.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGUpgrade Shrine", (
    EventOptionDefinition("pray", (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_upgradable_cards=1),
    EventOptionDefinition("sacrifice", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS, 2, Target.SELF),
    )),
))
