"""Warcry and upgrade; source: cards/BGRed/BGWarcry.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(draw: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DRAW_CARDS, draw, Target.SELF),
        Effect(EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP, 1, Target.SELF),
    )


UPGRADED = CardDefinition("BGWarcry+", 0, _effects(3),
                          exhaust=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGWarcry", 0, _effects(2), exhaust=True,
                      card_kind=CardKind.SKILL, upgrade=UPGRADED)
