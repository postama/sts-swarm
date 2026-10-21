"""Outmaneuver; source: cards/BGGreen/BGOutmaneuver.java.

The pinned mod notes uncertainty about Play Twice. The printed "when played"
condition is evaluated for each play of the same physical card, including a
replay, using whether that card was Retained last turn.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effect(energy: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.GAIN_ENERGY, energy, Target.SELF,
                   requires_retained_last_turn=True),)


UPGRADED = CardDefinition("BGOutmaneuver+", 0, _effect(3), retain=True)
CARD = CardDefinition("BGOutmaneuver", 0, _effect(2), retain=True,
                      upgrade=UPGRADED)
