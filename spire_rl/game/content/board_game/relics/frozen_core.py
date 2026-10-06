"""Frozen Core; source: relics/BGFrozenCore.java and powers/BGMetallicize2Power.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGFrozenCore",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.GAIN_METALLICIZE, 1, Target.SELF),),
    ),),
)
