"""Doubt curse; source: cards/BGCurse/BGDoubt.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


CARD = CardDefinition("BGDoubt", 0, (), playable=False, end_turn_effects=(
    Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
))
