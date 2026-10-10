"""Seek and upgrade; source: cards/BGBlue/BGSeek.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(count: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.SEARCH_DRAW_TO_HAND, count, Target.SELF),
        Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF),
    )


UPGRADED = CardDefinition("BGSeek+", 0, _effects(2),
                          exhaust=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGSeek", 0, _effects(1),
                      exhaust=True, card_kind=CardKind.SKILL, upgrade=UPGRADED)
