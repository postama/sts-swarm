import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, IMPERVIOUS


@pytest.mark.parametrize(("card", "base_block"), (
    (IMPERVIOUS, 6), (IMPERVIOUS.upgraded(), 8),
))
def test_impervious_grants_block_with_dexterity_then_exhausts(card, base_block):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
    state.player_dexterity = 1
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (base_block + 1, 1)
    assert result.exhaust_pile == [card.key]
    assert result.discard_pile == []


def test_impervious_variants_encode_block_magnitude_and_exhaust():
    for card, block in ((IMPERVIOUS, 6), (IMPERVIOUS.upgraded(), 8)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK
                   and token.resource == Resource.PLAYER_BLOCK
                   and token.amount == math.log1p(block) for token in tokens)
        assert any(token.kind == 7 for token in tokens)
