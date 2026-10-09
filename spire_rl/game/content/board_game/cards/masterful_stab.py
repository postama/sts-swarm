"""Masterful Stab; source: cards/BGGreen/BGMasterfulStab.java.

The source has a TODO about the changed-cost cap; the printed rule specifies a
fixed cost after HP loss, which the shared conditional-cost mechanic models.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGMasterful Stab+", 0,
    (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),),
    cost_if_player_lost_hp=1, card_kind=CardKind.ATTACK,
)
CARD = CardDefinition(
    "BGMasterful Stab", 0,
    (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    upgrade=UPGRADED, cost_if_player_lost_hp=2, card_kind=CardKind.ATTACK,
)
