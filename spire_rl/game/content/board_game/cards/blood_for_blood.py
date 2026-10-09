"""Blood for Blood; source: cards/BGRed/BGBloodForBlood.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


_DAMAGE = (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),)

UPGRADED = CardDefinition(
    "BGBlood for Blood+", 3, _DAMAGE,
    cost_if_player_lost_hp=0, card_kind=CardKind.ATTACK,
)
CARD = CardDefinition(
    "BGBlood for Blood", 3, _DAMAGE, upgrade=UPGRADED,
    cost_if_player_lost_hp=1, card_kind=CardKind.ATTACK,
)
