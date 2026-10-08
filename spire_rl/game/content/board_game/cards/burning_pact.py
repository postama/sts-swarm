"""Burning Pact and upgrade; source: cards/BGRed/BGBurningPact.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(draw: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
               min_chosen_cards=1),
        Effect(EffectType.DRAW_CARDS, draw, Target.SELF),
    )


UPGRADED = CardDefinition("BGBurning Pact+", 1, _effects(3))
CARD = CardDefinition("BGBurning Pact", 1, _effects(2), upgrade=UPGRADED)
