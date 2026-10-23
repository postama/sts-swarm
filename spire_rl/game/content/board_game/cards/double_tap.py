"""Double Tap and upgrade; source: cards/BGRed/BGDoubleTap.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.double_attack import POWER as DOUBLE_ATTACK


_REPLAY = Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK)

UPGRADED = CardDefinition("BGDouble Tap+", 0, (_REPLAY,), replayable=False)
CARD = CardDefinition("BGDouble Tap", 1, (_REPLAY,), upgrade=UPGRADED,
                      replayable=False)
