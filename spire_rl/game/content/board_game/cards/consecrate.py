"""Consecrate and upgrade; source: cards/BGPurple/BGConsecrate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGConsecrate+", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW),)
)
CARD = CardDefinition(
    "BGConsecrate", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW),),
    upgrade=UPGRADED,
)
