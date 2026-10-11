"""Judgment and upgrade; source: cards/BGPurple/BGJudgment.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGJudgment+", 1, (
    Effect(EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST, 8, Target.ENEMY),
), retain=True, card_kind=CardKind.SKILL)

CARD = CardDefinition("BGJudgment", 1, (
    Effect(EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST, 7, Target.ENEMY),
), ethereal=True, upgrade=UPGRADED, card_kind=CardKind.SKILL)
