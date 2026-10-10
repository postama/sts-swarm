"""Sadistic Nature and upgrade; source: cards/BGColorless/BGSadisticNature.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.sadistic import POWER as SADISTIC


def _effects(damage_per_token: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POWER, damage_per_token, Target.SELF,
                   power=SADISTIC),)


UPGRADED = CardDefinition("BGSadistic Nature+", 1, _effects(2), power=True)
CARD = CardDefinition("BGSadistic Nature", 1, _effects(1),
                      power=True, upgrade=UPGRADED)
