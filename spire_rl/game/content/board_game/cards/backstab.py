"""Backstab and upgrade; source: cards/BGGreen/BGBackstab.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY,
                   bonus_if_enemy_full_hp=2),)


UPGRADED = CardDefinition("BGBackstab+", 0, _effects(4), exhaust=True)
CARD = CardDefinition("BGBackstab", 0, _effects(2), exhaust=True, upgrade=UPGRADED)
