"""Anchor; source: relics/BGAnchor.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGAnchor",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
    ),),
    usable_as_payment=True,
    price=6,
)
