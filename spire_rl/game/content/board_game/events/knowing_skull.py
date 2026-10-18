"""Knowing Skull; source: events/BGKnowingSkull.java.

Choose two different rewards at most. Each costs one HP, bypassing Block;
the Gold reward is three Gold, while the card and potion rewards draw from
their physical decks. The source has no leave choice before the first reward.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


_POTION = (Effect(EffectType.LOSE_HP, 1, Target.SELF),
           Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF,
                  skip_if_potion_obtain_prevented=True))
_GOLD = (Effect(EffectType.LOSE_HP, 1, Target.SELF),
         Effect(EffectType.GAIN_GOLD, 3, Target.SELF))
_CARD = (Effect(EffectType.LOSE_HP, 1, Target.SELF),
         Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 3, Target.SELF))


EVENT = EventDefinition("BGKnowing Skull", (
    EventOptionDefinition("ask", next_stage="first"),
    EventOptionDefinition("first_potion", _POTION,
                          stage="first", next_stage="after_potion"),
    EventOptionDefinition("first_gold", _GOLD,
                          stage="first", next_stage="after_gold"),
    EventOptionDefinition("first_card", _CARD,
                          stage="first", next_stage="after_card"),
    EventOptionDefinition("after_potion_gold", _GOLD, stage="after_potion"),
    EventOptionDefinition("after_potion_card", _CARD, stage="after_potion"),
    EventOptionDefinition("after_potion_leave", stage="after_potion"),
    EventOptionDefinition("after_gold_potion", _POTION, stage="after_gold"),
    EventOptionDefinition("after_gold_card", _CARD, stage="after_gold"),
    EventOptionDefinition("after_gold_leave", stage="after_gold"),
    EventOptionDefinition("after_card_potion", _POTION, stage="after_card"),
    EventOptionDefinition("after_card_gold", _GOLD, stage="after_card"),
    EventOptionDefinition("after_card_leave", stage="after_card"),
))
