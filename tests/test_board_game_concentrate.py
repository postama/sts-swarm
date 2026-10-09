import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CONCENTRATE


@pytest.mark.parametrize("key,bonus", (("BGConcentrate", 0),
                                       ("BGConcentrate+", 1)))
def test_concentrate_discards_choice_for_energy_and_exhausts(key, bonus):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key, "BGStrike_G", "BGDefend_G"]
    assert PlayCard(0, hand_indices=(0, 1)) in legal_actions(state)
    result = step(state, PlayCard(0, hand_indices=(0, 1)))
    assert (result.energy, result.hand, result.discard_pile) == (
        state.energy + 2 + bonus, [], ["BGStrike_G", "BGDefend_G"])
    assert (result.exhaust_pile, result.cards_discarded_this_turn) == ([key], 2)


def test_upgraded_concentrate_gains_energy_without_discard():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = ["BGConcentrate+"]
    result = step(state, PlayCard(0))
    assert (result.energy, result.cards_discarded_this_turn) == (state.energy + 1, 0)


def test_concentrate_registered_and_encodes_discard_energy():
    assert CARDS[CONCENTRATE.key] is CONCENTRATE
    assert CARDS[CONCENTRATE.upgrade.key] is CONCENTRATE.upgrade
    for card in (CONCENTRATE, CONCENTRATE.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DISCARD_ANY_HAND for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ENERGY for token in tokens)
        assert any(token.resource == Resource.HAND_CARDS_DISCARDED for token in tokens)
