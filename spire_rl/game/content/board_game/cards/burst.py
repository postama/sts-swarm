"""Burst and upgrade; source: cards/BGGreen/BGBurst.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.burst import POWER as BURST_POWER


_REPLAY = Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BURST_POWER)

UPGRADED = CardDefinition("BGBurst+", 0, (_REPLAY,), copyable=False,
                          blocked_by_power=BURST_POWER)
CARD = CardDefinition("BGBurst", 1, (_REPLAY,), upgrade=UPGRADED,
                      copyable=False, blocked_by_power=BURST_POWER)
