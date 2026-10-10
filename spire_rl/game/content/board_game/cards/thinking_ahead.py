"""Thinking Ahead; source: cards/BGColorless/BGThinkingAhead.java.

Unlike Warcry, the source queues PutOnDeck only if another card is in hand
before the draw resolves.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(draw: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DRAW_CARDS, draw, Target.SELF),
        Effect(EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP, 1, Target.SELF,
               requires_nonempty_hand_before_effects=True),
    )


UPGRADED = CardDefinition("BGThinking Ahead+", 0, _effects(3),
                          exhaust=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGThinking Ahead", 0, _effects(2),
                      exhaust=True, card_kind=CardKind.SKILL, upgrade=UPGRADED)
