"""Blood Vial; source: relics/BGBloodVial.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGBlood Vial",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.HEAL, 1, Target.SELF),),
    ),),
)
