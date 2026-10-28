"""Stack and upgrade; source: cards/BGBlue/BGStack.java.

The printed Block target is any player; the pinned mod targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGStack+", 1, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.ANY_PLAYER, bonus_per_orb=1),
))
CARD = CardDefinition("BGStack", 1, (
    Effect(EffectType.GAIN_BLOCK, 0, Target.ANY_PLAYER, bonus_per_orb=1),
), upgrade=UPGRADED)
