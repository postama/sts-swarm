"""Impatience and upgrade; source: cards/BGColorless/BGImpatience.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGImpatience+", 0, (
    Effect(EffectType.DRAW_CARDS, 3, Target.SELF, max_attacks_in_hand=0),
))
CARD = CardDefinition("BGImpatience", 0, (
    Effect(EffectType.DRAW_CARDS, 2, Target.SELF, max_attacks_in_hand=0),
), upgrade=UPGRADED)
