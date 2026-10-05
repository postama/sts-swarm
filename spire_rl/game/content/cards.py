"""Card data for the first combat scenario."""

from ..definitions import CardDefinition, Effect, EffectType, Target


CARDS: dict[str, CardDefinition] = {
    "strike": CardDefinition("strike", 1, (Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),)),
    "defend": CardDefinition("defend", 1, (Effect(EffectType.GAIN_BLOCK, 5, Target.SELF),)),
    "heavy_strike": CardDefinition("heavy_strike", 2, (Effect(EffectType.DEAL_DAMAGE, 14, Target.ENEMY),)),
}
