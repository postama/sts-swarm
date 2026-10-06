"""Ancient Potion; source: potions/BGAncientPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGAncientPotion", (
        Effect(EffectType.CLEAR_WEAK, 0, Target.PLAYER),
        Effect(EffectType.CLEAR_VULNERABLE, 0, Target.PLAYER),
    )
)
