"""Ring of the Snake; source: relics/BGSnakeRing.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect

RELIC = RelicDefinition(
    "BGRing of the Snake",
    (TriggeredEffect(
        Trigger.COMBAT_START, 1.0,
        (Effect(EffectType.DRAW_CARDS, 2, Target.SELF),),
    ),),
    usable_as_payment=False,
)
