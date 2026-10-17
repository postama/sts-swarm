"""Ring of the Serpent; source: relics/BGRingOfTheSerpent.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target

RELIC = RelicDefinition(
    "BGRing of the Serpent", (),
    (Effect(EffectType.INCREASE_HAND_SIZE, 1, Target.SELF),),
    usable_as_payment=False,
)
