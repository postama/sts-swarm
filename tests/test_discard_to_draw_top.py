import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, legal_actions, new_game, step)


MOVE = CardDefinition("move-discard", 1, (
    Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP, 1, Target.SELF),
))
FILLER = CardDefinition("discard-filler", 0, ())
OTHER = CardDefinition("discard-other", 0, ())
CARDS = {card.key: card for card in (MOVE, FILLER, OTHER)}


def test_chosen_discard_moves_to_top_and_is_next_drawn():
    state = new_game(deck=tuple(CARDS), cards=CARDS, hand_size=3)
    state.hand = [MOVE.key]
    state.discard_pile = [FILLER.key, OTHER.key]
    state.draw_pile = []
    assert PlayCard(0, discard_index=0) in legal_actions(state)
    assert PlayCard(0, discard_index=1) in legal_actions(state)
    assert PlayCard(0) not in legal_actions(state)
    result = step(state, PlayCard(0, discard_index=0))
    assert result.draw_pile == [FILLER.key]
    assert result.discard_pile == [OTHER.key, MOVE.key]
    assert state.discard_pile == [FILLER.key, OTHER.key]


def test_empty_discard_allows_play_without_transfer():
    state = new_game(deck=(MOVE.key,), cards=CARDS, hand_size=1)
    state.hand = [MOVE.key]
    state.discard_pile = []
    assert PlayCard(0) in legal_actions(state)
    result = step(state, PlayCard(0))
    assert result.draw_pile == []
    assert result.discard_pile == [MOVE.key]


def test_discard_transfer_is_typed_for_encoder():
    token = next(token for token in mechanic_tokens(MOVE) if token.effect_type)
    assert token.effect_type == EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP
    assert token.resource == Resource.DISCARD_PILE_CARDS
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(MOVE).shape == (16,)
    with pytest.raises(ValueError, match="discard-to-draw"):
        Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP, 2, Target.SELF)
