from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, UseShiv, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, REFLEX, STORM_OF_STEEL
from spire_rl.game.content.board_game.relics import SHIVS


@pytest.mark.parametrize("key,bonus", (("BGStormOfSteel", 0),
                                       ("BGStormOfSteel+", 1)))
def test_storm_of_steel_discards_choice_and_gains_shivs(key, bonus):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key, "BGStrike_G", "BGDefend_G"]
    assert PlayCard(0, hand_indices=(0,)) in legal_actions(state)
    after = step(state, PlayCard(0, hand_indices=(0,)))
    assert (after.energy, after.shivs, after.hand, after.relics) == (
        state.energy - 1, 1 + bonus, ["BGDefend_G"], (SHIVS,))
    assert (after.discard_pile, after.cards_discarded_this_turn) == (
        ["BGStrike_G", key], 1)
    used = step(after, UseShiv())
    assert (used.enemy_hp, used.shivs) == (19, bonus)


def test_upgraded_storm_of_steel_gains_shiv_with_no_discard():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = ["BGStormOfSteel+"]
    result = step(state, PlayCard(0, hand_indices=()))
    assert (result.shivs, result.cards_discarded_this_turn) == (1, 0)


def test_storm_of_steel_registered_and_encodes_discard_scaling():
    assert CARDS[STORM_OF_STEEL.key] is STORM_OF_STEEL
    assert CARDS[STORM_OF_STEEL.upgrade.key] is STORM_OF_STEEL.upgrade
    for card in (STORM_OF_STEEL, STORM_OF_STEEL.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DISCARD_ANY_HAND for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_SHIV for token in tokens)
        assert any(token.resource == Resource.HAND_CARDS_DISCARDED for token in tokens)


def test_storm_of_steel_discard_triggers_reflex_before_shiv_choice():
    for card, bonus in ((STORM_OF_STEEL, 0), (STORM_OF_STEEL.upgrade, 1)):
        state = new_game(deck=(), cards=CARDS, enemy_attack=0)
        state.hand = [card.key, REFLEX.key]
        state.draw_pile = ["BGStrike_G", "BGDefend_G"]
        result = step(state, PlayCard(0, hand_indices=(0,)))
        assert result.hand == ["BGDefend_G", "BGStrike_G"]
        assert result.discard_pile == [REFLEX.key, card.key]
        assert result.shivs == 1 + bonus

        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_SHIV and
                   token.resource == Resource.SHIVS and
                   token.amount == log1p(bonus) and
                   token.per_hand_discard == log1p(1) for token in tokens)
