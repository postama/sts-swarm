"""Lantern; source: relics/BGLantern.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGLantern",
    (TriggeredEffect(
        Trigger.FIRST_TURN_START, 1.0,
        (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
    ),),
    usable_as_payment=True, price=6,
)
