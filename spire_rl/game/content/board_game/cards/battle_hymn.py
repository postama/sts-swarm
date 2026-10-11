"""Battle Hymn and upgrade; source: cards/BGPurple/BGBattleHymn.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.battle_hymn import POWER


UPGRADED = CardDefinition("BGBattleHymn+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGBattleHymn", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
