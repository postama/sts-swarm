"""Heavy Blade and upgrade; source: cards/BGRed/BGHeavyBlade.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGHeavy Blade+", 2,
    (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, strength_multiplier=5),),
)
CARD = CardDefinition(
    "BGHeavy Blade", 2,
    (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, strength_multiplier=3),),
    upgrade=UPGRADED,
)
