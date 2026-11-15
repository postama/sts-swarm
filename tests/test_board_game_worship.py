import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseAutoplayOrder, EffectType, PlayCard,
                           PlayQueuedCard, Resource, new_game, legal_actions,
                           step)
from spire_rl.game.content.board_game.cards import CARDS, HAVOC, WORSHIP


@pytest.mark.parametrize(("card", "retained"), (
    (WORSHIP, False), (WORSHIP.upgraded(), True),
))
def test_worship_x_uses_energy_and_miracles_then_gains_one_more(card, retained):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.energy = 1
    state.miracles = 2
    assert card.retain is retained
    assert PlayCard(0, x_energy=3) in legal_actions(state)
    played = step(state, PlayCard(0, x_energy=3))
    assert (played.energy, played.miracles, played.exhaust_pile) == (0, 4, [card.key])


def test_worship_at_zero_x_still_gains_one_miracle():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [WORSHIP.key]
    state.energy = 0
    played = step(state, PlayCard(0, x_energy=0))
    assert (played.energy, played.miracles) == (0, 1)


def test_worship_card_overflow_converts_to_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [WORSHIP.key]
    state.energy = 2
    state.miracles = 5
    played = step(state, PlayCard(0, x_energy=2))
    assert (played.energy, played.miracles) == (3, 5)


def test_autoplayed_worship_does_not_convert_overflow_to_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [HAVOC.key]
    state.draw_pile = [WORSHIP.key]
    state.miracles = 5
    chosen = step(step(state, PlayCard(0)), ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert (played.energy, played.miracles) == (2, 5)
    assert WORSHIP.key in played.exhaust_pile


def test_worship_encoder_exposes_miracle_gain_and_x_scaling():
    for card in (WORSHIP, WORSHIP.upgraded()):
        assert CARDS[card.key] is card
        assert any(token.effect_type == EffectType.GAIN_MIRACLES
                   and token.resource == Resource.MIRACLES
                   and token.amount == pytest.approx(math.log1p(1))
                   and token.x_amount_per_energy == pytest.approx(math.log1p(1))
                   for token in mechanic_tokens(card))
