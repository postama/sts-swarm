import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseScryDiscards, EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_WATCHER, THIRD_EYE


@pytest.mark.parametrize(("card", "block", "scry_count"), (
    (THIRD_EYE, 2, 3), (THIRD_EYE.upgraded(), 3, 5),
))
def test_third_eye_gains_block_then_scries(card, block, scry_count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 5
    pending = step(state, PlayCard(0))
    assert (pending.energy, pending.block, len(pending.pending_scry_cards)) == (
        2, block, scry_count)
    resolved = step(pending, ChooseScryDiscards((0,)))
    assert (len(resolved.draw_pile), resolved.pending_scry_cards) == (4, ())
    assert CARDS[card.key] is card
    tokens = mechanic_tokens(card)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.amount == pytest.approx(math.log1p(block)) for token in tokens)
    assert any(token.effect_type == EffectType.SCRY
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == pytest.approx(math.log1p(scry_count))
               for token in tokens)
