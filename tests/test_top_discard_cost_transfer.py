import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


MOVE = CardDefinition("move-top-zero", 0, (
    Effect(EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND, 0, Target.SELF),
))
ZERO = CardDefinition("top-zero", 0, ())
ONE = CardDefinition("top-one", 1, ())
CARDS = {card.key: card for card in (MOVE, ZERO, ONE)}


@pytest.mark.parametrize("discard,expected_hand,expected_discard", [
    ([ONE.key, ZERO.key], [ZERO.key], [ONE.key, MOVE.key]),
    ([ZERO.key, ONE.key], [], [ZERO.key, ONE.key, MOVE.key]),
    ([], [], [MOVE.key]),
])
def test_only_matching_top_discard_card_returns_to_hand(discard, expected_hand,
                                                         expected_discard):
    state = new_game(deck=tuple(CARDS), cards=CARDS, hand_size=3)
    state.hand = [MOVE.key]
    state.discard_pile = discard.copy()
    result = step(state, PlayCard(0))
    assert result.hand == expected_hand
    assert result.discard_pile == expected_discard


def test_top_discard_transfer_is_typed_for_encoder():
    token = next(t for t in mechanic_tokens(MOVE) if t.effect_type)
    assert token.effect_type == EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND
    assert token.resource == Resource.DISCARD_PILE_CARDS
    assert any(t.kind == 56 and t.resource == Resource.PRINTED_CARD_COST
               for t in mechanic_tokens(MOVE))
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(MOVE).shape == (16,)
    with pytest.raises(ValueError, match="top-discard transfer"):
        Effect(EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND, 0, Target.ENEMY)


def test_top_discard_uses_printed_cost_even_when_discounted_to_zero():
    discounted = CardDefinition("discounted", 1, (),
                                cost_reduction_per_power_in_play=1)
    cards = {**CARDS, discounted.key: discounted}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [MOVE.key]
    state.discard_pile = [discounted.key]
    state.active_powers = ["active-power"]

    result = step(state, PlayCard(0))

    assert result.hand == []
    assert result.discard_pile == [discounted.key, MOVE.key]
