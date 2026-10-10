"""Shame curse; source: cards/BGCurse/BGShame.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGShame", 0, (), playable=False,
                      card_kind=CardKind.CURSE, end_turn_effects=(
    Effect(EffectType.LOSE_BLOCK, 1, Target.PLAYER),
))
