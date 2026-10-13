"""Electrodynamics and upgrade. Source: cards/BGBlue/BGElectrodynamics.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs.lightning import ORB as LIGHTNING
from ..powers.electro import POWER as ELECTRO


def _effects(orb_count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ELECTRO),
        Effect(EffectType.CHANNEL_ORB, orb_count, Target.SELF, orb=LIGHTNING),
    )


UPGRADED = CardDefinition("BGElectrodynamics+", 2, _effects(3), power=True)
CARD = CardDefinition("BGElectrodynamics", 2, _effects(2),
                      power=True, upgrade=UPGRADED)
