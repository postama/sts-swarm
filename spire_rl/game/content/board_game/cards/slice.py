"""Slice; source: cards/BGGreen/BGSlice.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSlice+", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY, bonus_if_shivs=1),
), card_kind=CardKind.ATTACK)

CARD = CardDefinition("BGSlice", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY, bonus_if_shivs=1),
), upgrade=UPGRADED, card_kind=CardKind.ATTACK)
