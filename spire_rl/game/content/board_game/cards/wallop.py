"""Wallop and upgrade; source: cards/BGPurple/BGWallop.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _attack(damage: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY,
                   gain_block_equal_enemy_hp_lost=True),)


UPGRADED = CardDefinition("BGWallop+", 2, _attack(3))
CARD = CardDefinition("BGWallop", 2, _attack(2), upgrade=UPGRADED)
