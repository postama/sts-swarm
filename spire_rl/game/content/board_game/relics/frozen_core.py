"""Frozen Core; source: relics/BGFrozenCore.java and powers/BGMetallicize2Power.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..powers.metallicize_2 import POWER as METALLICIZE_2

RELIC = RelicDefinition(
    "BGFrozenCore",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                power=METALLICIZE_2),),
    ),),
    usable_as_payment=False,
)
