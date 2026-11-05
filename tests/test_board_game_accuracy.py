from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, UseShiv, new_game, step
from spire_rl.game.content.board_game.cards import ACCURACY, CARDS
from spire_rl.game.content.board_game.powers import ACCURACY as ACCURACY_POWER


@pytest.mark.parametrize("key,cost", (("BGAccuracy", 1), ("BGAccuracy+", 0)))
def test_accuracy_card_grants_power_and_boosts_shivs(key, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key, "BGBladeDance"]
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.power_stacks[ACCURACY_POWER.key]) == (
        state.energy - cost, 1)
    dancing = step(powered, PlayCard(0))
    used = step(dancing, UseShiv())
    assert (used.shivs, used.enemy_hp) == (1, 18)


def test_accuracy_card_registered_and_encodes_power_bonus():
    assert CARDS[ACCURACY.key] is ACCURACY
    assert CARDS[ACCURACY.upgrade.key] is ACCURACY.upgrade
    for card, cost in ((ACCURACY, 1), (ACCURACY.upgrade, 0)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == log1p(1) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_SHIV_DAMAGE_BONUS
                   and token.resource == Resource.SHIVS for token in tokens)
        assert any(token.kind == 3 and token.resource == Resource.ENERGY
                   and token.amount == log1p(cost) for token in tokens)
