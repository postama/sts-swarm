"""Black Blood; source: relics/BGBlackBlood.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGBlack Blood",
    (TriggeredEffect(
        Trigger.VICTORY, 1.0,
        (Effect(EffectType.HEAL, 2, Target.SELF),),
    ),),
    usable_as_payment=False,
)
