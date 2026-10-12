"""Base Iron Wave; source: cards/BGRed/BGIronWave.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from .iron_wave_shield import CARD as SHIELD
from .iron_wave_spear import CARD as SPEAR


UPGRADED = CardDefinition(
    "BGIron Wave+", 1, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(SPEAR, SHIELD)),
    ), card_kind=CardKind.ATTACK,
)

CARD = CardDefinition(
    "BGIron Wave", 1, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), upgrade=UPGRADED,
)
