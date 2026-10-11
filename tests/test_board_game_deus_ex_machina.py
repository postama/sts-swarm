import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEUS_EX_MACHINA


@pytest.mark.parametrize(("card", "amount"), (
    (DEUS_EX_MACHINA, 2), (DEUS_EX_MACHINA.upgraded(), 3),
))
def test_deus_ex_machina_gains_miracles_and_exhausts(card, amount):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.energy, played.miracles, played.exhaust_pile) == (3, amount, [card.key])
    assert CARDS[card.key] is card
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES
               and token.amount == pytest.approx(math.log1p(amount))
               for token in mechanic_tokens(card))


def test_deus_ex_machina_surplus_miracles_become_energy():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [DEUS_EX_MACHINA.key]
    state.miracles = 5
    played = step(state, PlayCard(0))
    assert (played.energy, played.miracles) == (5, 5)
