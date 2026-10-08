"""Bane and upgrade; source: cards/BGGreen/BGBane.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGBane+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, bonus_if_enemy_poisoned=2),
))
CARD = CardDefinition("BGBane", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY, bonus_if_enemy_poisoned=2),
), upgrade=UPGRADED)
