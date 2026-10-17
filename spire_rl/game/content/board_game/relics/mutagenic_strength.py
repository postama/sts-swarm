"""Mutagenic Strength; source: relics/BGMutagenicStrength.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGMutagenicStrength",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF),),
    ),),
    usable_as_payment=True, price=6,
)
