"""Doubt curse; source: cards/BGCurse/BGDoubt.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGDoubt", 0, (), playable=False,
                      card_kind=CardKind.CURSE, end_turn_effects=(
    Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
))
