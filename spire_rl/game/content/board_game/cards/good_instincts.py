"""Base and upgraded Good Instincts; source: cards/BGColorless/BGGoodInstincts.java.

The printed Block target is any player; the pinned mod marks it as a TODO.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGGood Instincts+", 0, (Effect(EffectType.GAIN_BLOCK, 2, Target.ANY_PLAYER),)
)
CARD = CardDefinition(
    "BGGood Instincts", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.ANY_PLAYER),),
    upgrade=UPGRADED,
)
