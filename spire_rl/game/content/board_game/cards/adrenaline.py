"""Adrenaline and upgrade; source: cards/BGGreen/BGAdrenaline.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(energy: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_ENERGY, energy, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    )


UPGRADED = CardDefinition("BGAdrenaline+", 0, _effects(2), exhaust=True)
CARD = CardDefinition("BGAdrenaline", 0, _effects(1), exhaust=True, upgrade=UPGRADED)
