"""Empty Mind and upgrade; source: cards/BGPurple/BGEmptyMind.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


def _effects(draw: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DRAW_CARDS, draw, Target.SELF),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.NEUTRAL),
    )


UPGRADED = CardDefinition("BGEmptyMind+", 1, _effects(3), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGEmptyMind", 1, _effects(2),
                      upgrade=UPGRADED, card_kind=CardKind.SKILL)
