"""Orichalcum; source: relics/BGOrichalcum.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGOrichalcum",
    (TriggeredEffect(
        Trigger.END_TURN, 1.0,
        (Effect(EffectType.GAIN_BLOCK_IF_NO_BLOCK, 1, Target.SELF),),
    ),),
    usable_as_payment=True, price=5,
)
