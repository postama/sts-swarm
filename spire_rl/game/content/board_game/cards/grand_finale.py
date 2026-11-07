"""Grand Finale; source: cards/BGGreen/BGGrandFinale.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGGrandFinale+", 0, (Effect(EffectType.DEAL_DAMAGE, 12, Target.CHOSEN_ENEMY_ROW),),
    requires_empty_draw_pile=True,
)

CARD = CardDefinition(
    "BGGrandFinale", 0, (Effect(EffectType.DEAL_DAMAGE, 10, Target.CHOSEN_ENEMY_ROW),),
    upgrade=UPGRADED, requires_empty_draw_pile=True,
)
