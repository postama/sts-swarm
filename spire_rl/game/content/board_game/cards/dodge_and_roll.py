"""Dodge and Roll and upgrade; source: cards/BGGreen/BGDodgeAndRoll.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _blocks(count: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),) * count


UPGRADED = CardDefinition("BGDodgeAndRoll+", 1, _blocks(3))
CARD = CardDefinition("BGDodgeAndRoll", 1, _blocks(2), upgrade=UPGRADED)
