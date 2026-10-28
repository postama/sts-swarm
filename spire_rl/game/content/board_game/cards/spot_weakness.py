"""Spot Weakness and upgrade; source: cards/BGRed/BGSpotWeakness.java and actions/BGSpotWeaknessAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSpot Weakness+", 1, (
    Effect(EffectType.GAIN_STRENGTH, 1, Target.ANY_PLAYER, max_enemy_roll=4),
))
CARD = CardDefinition("BGSpot Weakness", 1, (
    Effect(EffectType.GAIN_STRENGTH, 1, Target.ANY_PLAYER, max_enemy_roll=3),
), upgrade=UPGRADED)
