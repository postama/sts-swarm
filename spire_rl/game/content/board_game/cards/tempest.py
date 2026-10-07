"""Tempest and upgrade; source: cards/BGBlue/BGTempest.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs.lightning import ORB as LIGHTNING


def _effects(extra_channels: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING,
                   x_repeat_per_energy=1, x_bonus_repeats=extra_channels),)


UPGRADED = CardDefinition("BGTempest+", -1, _effects(1), exhaust=True)
CARD = CardDefinition("BGTempest", -1, _effects(0), exhaust=True,
                      upgrade=UPGRADED)
