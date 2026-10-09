"""Choke; source: cards/BGGreen/BGChoke.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(base_damage: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, base_damage, Target.ENEMY,
                   bonus_per_enemy_weak=1, bonus_per_enemy_poison=1),)


UPGRADED = CardDefinition("BGChoke+", 2, _effects(4), card_kind=CardKind.ATTACK)
CARD = CardDefinition("BGChoke", 2, _effects(3), upgrade=UPGRADED,
                      card_kind=CardKind.ATTACK)
