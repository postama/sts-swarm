"""Inner Peace and upgrade; source: cards/BGPurple/BGInnerPeace.java and actions/BGInnerPeaceAction.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


def _effects(draw: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DRAW_CARDS, draw, Target.SELF,
               requires_stance=Stance.CALM),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.CALM,
               excludes_stance=Stance.CALM),
    )


UPGRADED = CardDefinition("BGInnerPeace+", 1, _effects(4), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGInnerPeace", 1, _effects(3),
                      upgrade=UPGRADED, card_kind=CardKind.SKILL)
