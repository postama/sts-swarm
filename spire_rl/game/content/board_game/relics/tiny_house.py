"""Tiny House; source: relics/BGTinyHouse.java.

Its onEquip creates a card pack, random potion, three Gold, and one card
upgrade reward. The printed description says to discard the relic after use.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGTiny House", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
        Effect(EffectType.OFFER_GOLD_REWARD, 3, Target.SELF),
        Effect(EffectType.OFFER_MASTER_DECK_CARD_UPGRADE, 1, Target.SELF),
    )),
), consumed_on_equip=True, usable_as_payment=False)
