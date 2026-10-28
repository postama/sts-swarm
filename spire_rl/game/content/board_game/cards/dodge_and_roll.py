"""Dodge and Roll and upgrade; source: cards/BGGreen/BGDodgeAndRoll.java.

Each printed Block grant may go to any player; the pinned mod targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _blocks(count: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.GAIN_BLOCK, 1, Target.ANY_PLAYER),) * count


UPGRADED = CardDefinition("BGDodgeAndRoll+", 1, _blocks(3))
CARD = CardDefinition("BGDodgeAndRoll", 1, _blocks(2), upgrade=UPGRADED)
