"""Mind Blast and upgrade; source: cards/BGColorless/BGMindBlast.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGMind Blast+", 2,
    (Effect(EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE, 1, Target.ENEMY),),
)
CARD = CardDefinition(
    "BGMind Blast", 2,
    (Effect(EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE, 0, Target.ENEMY),),
    upgrade=UPGRADED,
)
