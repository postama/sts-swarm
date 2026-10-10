"""Panache and upgrade; source: cards/BGColorless/BGPanache.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.panache import POWER as PANACHE_POWER


def _effects(damage: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POWER, damage, Target.SELF,
                   power=PANACHE_POWER),)


UPGRADED = CardDefinition("BGPanache+", 0, _effects(5), power=True)
CARD = CardDefinition("BGPanache", 0, _effects(3), power=True,
                      upgrade=UPGRADED)
