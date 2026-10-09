"""Dagger Throw; source: cards/BGGreen/BGDaggerThrow.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGDaggerThrow+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), card_kind=CardKind.ATTACK)

CARD = CardDefinition("BGDaggerThrow", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.ATTACK)
