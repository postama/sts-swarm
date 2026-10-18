"""N'loth; source: events/BGNloth.java.

The source creates N'loth's Gift but never equips it. Its reachable trades
surrender a secretly selected payable relic for a rare card offer, or a chosen
potion for one direct rare card. The third option leaves without a reward.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGNloth", (
    EventOptionDefinition("give_relic", (
        Effect(EffectType.PAY_RANDOM_RELIC, 1, Target.SELF),
        Effect(EffectType.OFFER_RARE_CARD_CHOICE, 3, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("give_potion", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RARE_CARDS, 1, Target.SELF),
    ), min_potions=1),
    EventOptionDefinition("leave"),
), select_hidden_payable_relic=True, locks_relic_activation=True)
