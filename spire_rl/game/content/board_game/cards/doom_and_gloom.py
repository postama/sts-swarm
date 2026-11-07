"""Doom and Gloom and upgrade; source: cards/BGBlue/BGDoomAndGloom.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import DARK

_CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=DARK)

UPGRADED = CardDefinition("BGDoomAndGloom+", 2, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.CHOSEN_ENEMY_ROW), _CHANNEL,
))
CARD = CardDefinition("BGDoomAndGloom", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW), _CHANNEL,
), upgrade=UPGRADED)
