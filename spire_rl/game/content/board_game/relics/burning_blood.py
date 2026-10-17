"""Burning Blood; source: relics/BGBurningBlood.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BoardGame:BurningBlood",
    (TriggeredEffect(
        Trigger.VICTORY, 1.0,
        (Effect(EffectType.HEAL, 1, Target.SELF),),
    ),),
    usable_as_payment=False,
)
