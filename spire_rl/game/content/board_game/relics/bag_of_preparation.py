"""Bag of Preparation; source: relics/BGBagOfPreparation.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGBag of Preparation",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.DRAW_CARDS, 2, Target.SELF),),
    ),),
    usable_as_payment=True,
    price=7,
)
