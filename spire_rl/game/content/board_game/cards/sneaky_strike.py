"""Sneaky Strike; source: cards/BGGreen/BGSneakyStrike.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSneakyStrike+", 2, (
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
    Effect(EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN, 2, Target.SELF),
), strike=True, card_kind=CardKind.ATTACK)

CARD = CardDefinition("BGSneakyStrike", 2, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
    Effect(EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN, 2, Target.SELF),
), upgrade=UPGRADED, strike=True, card_kind=CardKind.ATTACK)
