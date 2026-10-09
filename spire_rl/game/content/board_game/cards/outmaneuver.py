"""Outmaneuver; source: cards/BGGreen/BGOutmaneuver.java.

The source leaves repeated-play activation unresolved. A replay currently uses
the retained status of the card that initiated it.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effect(energy: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.GAIN_ENERGY, energy, Target.SELF,
                   requires_retained_last_turn=True),)


UPGRADED = CardDefinition("BGOutmaneuver+", 0, _effect(3), retain=True)
CARD = CardDefinition("BGOutmaneuver", 0, _effect(2), retain=True,
                      upgrade=UPGRADED)
