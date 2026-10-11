import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, COLLECT
from spire_rl.game.content.board_game.relics import MIRACLES


@pytest.mark.parametrize(("card", "gain"), ((COLLECT, 2), (COLLECT.upgraded(), 3)))
def test_collect_gains_miracles_and_exhausts(card, gain):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.energy, played.miracles, played.exhaust_pile) == (2, gain, [card.key])
    assert MIRACLES in played.relics
    assert CARDS[card.key] is card
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES
               and token.amount == pytest.approx(math.log1p(gain))
               for token in mechanic_tokens(card))


def test_collect_surplus_miracles_become_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [COLLECT.upgraded().key]
    state.energy = 1
    state.miracles = 5
    played = step(state, PlayCard(0))
    assert (played.energy, played.miracles) == (3, 5)
