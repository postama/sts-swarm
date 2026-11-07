"""All-Out Attack; source: cards/BGGreen/BGAllOutAttack.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGAllOutAttack+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.CHOSEN_ENEMY_ROW),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), card_kind=CardKind.ATTACK)

CARD = CardDefinition("BGAllOutAttack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.ATTACK)
