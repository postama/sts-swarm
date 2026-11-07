"""Die Die Die and upgrade; source: cards/BGGreen/BGDieDieDie.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGDieDieDie+", 1, (Effect(EffectType.DEAL_DAMAGE, 4, Target.CHOSEN_ENEMY_ROW),), exhaust=True
)
CARD = CardDefinition(
    "BGDieDieDie", 1, (Effect(EffectType.DEAL_DAMAGE, 3, Target.CHOSEN_ENEMY_ROW),),
    exhaust=True, upgrade=UPGRADED,
)
