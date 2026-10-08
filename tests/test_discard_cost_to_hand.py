import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


MOVE = CardDefinition("move-cost-zero", 1, (
    Effect(EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND, 0, Target.SELF),
))
ZERO = CardDefinition("zero", 0, ())
ONE = CardDefinition("one", 1, ())
CARDS = {card.key: card for card in (MOVE, ZERO, ONE)}


def test_matching_cost_discard_cards_move_to_hand_in_order():
    state = new_game(deck=tuple(CARDS), cards=CARDS, hand_size=3)
    state.hand = [MOVE.key]
    state.discard_pile = [ZERO.key, ONE.key, ZERO.key]
    result = step(state, PlayCard(0))
    assert result.hand == [ZERO.key, ZERO.key]
    assert result.discard_pile == [ONE.key, MOVE.key]
    assert state.discard_pile == [ZERO.key, ONE.key, ZERO.key]


def test_matching_cost_transfer_is_typed_for_encoder():
    token = next(t for t in mechanic_tokens(MOVE) if t.effect_type)
    assert token.effect_type == EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND
    assert token.resource == Resource.DISCARD_PILE_CARDS
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(MOVE).shape == (16,)
    with pytest.raises(ValueError, match="discard-to-hand"):
        Effect(EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND, 0, Target.ENEMY)
