"""The Cleric; source: events/BGCleric.java.

The printed board-game option costs are 1 Gold to heal 3 HP, 2 Gold to upgrade
one card, and 3 Gold to remove one card. The mod's upgrade branch checks for
2 Gold but omits its deduction; this definition follows the printed cost.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGThe Cleric", (
    EventOptionDefinition("heal", (
        Effect(EffectType.LOSE_GOLD, 1, Target.SELF),
        Effect(EffectType.HEAL, 3, Target.SELF),
    ), min_gold=1),
    EventOptionDefinition("upgrade", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=2),
    EventOptionDefinition("remove", (
        Effect(EffectType.LOSE_GOLD, 3, Target.SELF,
               requires_purgeable_master_deck_card=True),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=3),
    EventOptionDefinition("leave"),
))
