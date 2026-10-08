import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, Resource, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


DRAW = CardDefinition("draw-to-six", 0, (
    Effect(EffectType.DRAW_TO_HAND_SIZE, 6, Target.SELF),
))
FILLER = CardDefinition("filler", 0, ())


def test_draw_to_hand_size_counts_hand_after_play_and_caps_at_available_cards():
    state = new_game(deck=(DRAW.key, *([FILLER.key] * 8)),
                     cards={DRAW.key: DRAW, FILLER.key: FILLER}, hand_size=1)
    state.hand = [DRAW.key, FILLER.key, FILLER.key]
    state.draw_pile = [FILLER.key] * 5
    result = step(state, PlayCard(0))
    assert len(result.hand) == 6
    assert len(result.draw_pile) == 1
    assert result.discard_pile == [DRAW.key]

    state.hand = [DRAW.key]
    state.draw_pile = [FILLER.key] * 2
    state.discard_pile = []
    result = step(state, PlayCard(0))
    assert len(result.hand) == 2


def test_draw_to_hand_size_does_not_draw_when_hand_already_full():
    state = new_game(deck=(DRAW.key, *([FILLER.key] * 7)),
                     cards={DRAW.key: DRAW, FILLER.key: FILLER}, hand_size=1)
    state.hand = [DRAW.key, *([FILLER.key] * 6)]
    state.draw_pile = [FILLER.key]
    result = step(state, PlayCard(0))
    assert len(result.hand) == 6
    assert result.draw_pile == [FILLER.key]


def test_draw_to_hand_size_encoder_marks_hand_resource_and_target_size():
    token = next(t for t in mechanic_tokens(DRAW)
                 if t.effect_type == EffectType.DRAW_TO_HAND_SIZE)
    assert token.resource == Resource.HAND_CARDS
    assert token.amount == math.log1p(6)
    with pytest.raises(ValueError, match="self"):
        Effect(EffectType.DRAW_TO_HAND_SIZE, 6, Target.ENEMY)
