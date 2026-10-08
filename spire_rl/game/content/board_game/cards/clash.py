"""Clash and upgrade; source: cards/BGRed/BGClash.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGClash+", 0, (
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
), attack_only_hand=True)
CARD = CardDefinition("BGClash", 0, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
), attack_only_hand=True, upgrade=UPGRADED)
