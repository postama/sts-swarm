"""We Meet Again; source: events/BGWeMeetAgain.java.

The reachable trades give one random relic for 4 Gold, one chosen payable
relic, or one purgeable Uncommon/Rare card. The source also offers Leave even
when a trade is possible and locks clickable relics while the menu is open.
"""

from ....definitions import (CardRarity, Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGWeMeetAgain", (
    EventOptionDefinition("give_gold", (
        Effect(EffectType.LOSE_GOLD, 4, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    ), min_gold=4),
    EventOptionDefinition("give_relic", (
        Effect(EffectType.PAY_CHOSEN_RELIC, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("give_card", (
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF,
               allowed_card_rarities=(CardRarity.UNCOMMON, CardRarity.RARE)),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    )),
    EventOptionDefinition("leave"),
), locks_relic_activation=True)
