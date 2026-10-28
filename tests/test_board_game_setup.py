import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SETUP


@pytest.mark.parametrize("card,gain", ((SETUP, 1), (SETUP.upgrade, 2)))
def test_setup_gains_energy_and_exhausts(card, gain):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
    after = step(state, PlayCard(0))
    assert after.energy == state.energy + gain
    assert after.exhaust_pile == [card.key]
    assert after.discard_pile == []


def test_setup_registered_and_encodes_energy_gain():
    assert CARDS[SETUP.key] is SETUP
    assert CARDS[SETUP.upgrade.key] is SETUP.upgrade
    for card, gain in ((SETUP, 1), (SETUP.upgrade, 2)):
        assert any(token.effect_type == EffectType.GAIN_ENERGY and
                   token.target == Target.ANY_PLAYER and
                   token.resource == Resource.ENERGY and
                   token.amount == math.log1p(gain)
                   for token in mechanic_tokens(card))
