"""Shame curse; source: cards/BGCurse/BGShame.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


CARD = CardDefinition("BGShame", 0, (), playable=False, end_turn_effects=(
    Effect(EffectType.LOSE_BLOCK, 1, Target.PLAYER),
))
