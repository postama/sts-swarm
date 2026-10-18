"""Bonfire Elementals; source: events/BGBonfire.java.

Offering a purgeable card gives a rarity-dependent result. An Uncommon heals 3
before removal, a Rare heals to maximum before removal, and a Curse costs 1 HP
after removal. Basic, Common, and Special cards give no resource reward. The
source's Curse metric says 2 damage, but the executable branch applies 1 HP
loss, bypassing Block.
"""

from ....definitions import (CardRarity, Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGBonfire Elementals", (
    EventOptionDefinition("offer_card", (
        Effect(EffectType.HEAL, 3, Target.SELF,
               required_selected_card_rarity=CardRarity.UNCOMMON),
        Effect(EffectType.HEAL_TO_MAX_HP, 0, Target.SELF,
               required_selected_card_rarity=CardRarity.RARE),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
        Effect(EffectType.LOSE_HP, 1, Target.SELF,
               required_selected_card_rarity=CardRarity.CURSE),
    )),
))
