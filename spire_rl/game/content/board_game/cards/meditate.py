"""Meditate and upgrade; source: cards/BGPurple/BGMeditate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Stance, Target
from ..powers.conclusion import POWER as CONCLUSION


def _effects(count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN, count, Target.SELF),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.CALM),
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=CONCLUSION),
    )


UPGRADED = CardDefinition("BGMeditate+", 1, _effects(2))
CARD = CardDefinition("BGMeditate", 1, _effects(1), upgrade=UPGRADED)
