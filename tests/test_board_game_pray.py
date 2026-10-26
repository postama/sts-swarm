import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PRAY, PROSTRATE


@pytest.mark.parametrize(("card", "surplus"), ((PRAY, 1), (PRAY.upgraded(), 2)))
def test_pray_converts_excess_miracles_before_drawing_and_locking_draw(card, surplus):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [PROSTRATE.key, PROSTRATE.key]
    state.miracles = 5

    result = step(state, PlayCard(0))

    assert result.miracles == 5
    assert result.energy == 2 + surplus
    assert result.hand == [PROSTRATE.key, PROSTRATE.key]
    assert result.no_draw
    assert [token.effect_type for token in mechanic_tokens(card) if token.effect_type] == [
        EffectType.GAIN_MIRACLES,
        EffectType.DRAW_CARDS,
        EffectType.PREVENT_DRAW,
    ]


def test_pray_still_gains_miracle_when_draw_is_already_prevented():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [PRAY.key]
    state.draw_pile = [PROSTRATE.key, PROSTRATE.key]
    state.no_draw = True

    result = step(state, PlayCard(0))

    assert result.miracles == 1
    assert result.hand == []
    assert result.draw_pile == [PROSTRATE.key, PROSTRATE.key]
    assert result.no_draw
