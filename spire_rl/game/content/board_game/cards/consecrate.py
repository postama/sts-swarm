"""Consecrate and upgrade; source: cards/BGPurple/BGConsecrate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGConsecrate+", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),)
)
CARD = CardDefinition(
    "BGConsecrate", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES),),
    upgrade=UPGRADED,
)
