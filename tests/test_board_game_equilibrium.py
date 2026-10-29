import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseRetainCards, EffectType, EndTurn,
                           PlayCard, Resource, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, EQUILIBRIUM
from spire_rl.game.content.board_game.powers import TEMPORARY_RETAIN_CARDS


@pytest.mark.parametrize("card,block,capacity", (
    (EQUILIBRIUM, 3, 1), (EQUILIBRIUM.upgrade, 4, 2),
))
def test_equilibrium_grants_block_and_one_turn_retain_choice(card, block, capacity):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.SKILL
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, "BGStrike_B", "BGDefend_B", "BGZap"]
    state.player_dexterity = 1
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.block) == (state.energy - 2, block + 1)
    assert powered.power_stacks[TEMPORARY_RETAIN_CARDS.key] == capacity
    pending = step(powered, EndTurn())
    assert pending.pending_retain_choice
    assert pending.temporary_chosen_retain_capacity == capacity
    assert ChooseRetainCards(tuple(range(capacity))) in legal_actions(pending)
    if capacity == 1:
        assert ChooseRetainCards((0, 1)) not in legal_actions(pending)
    finished = step(pending, ChooseRetainCards(tuple(range(capacity))))
    assert finished.hand[:capacity] == ["BGStrike_B", "BGDefend_B"][:capacity]
    assert finished.temporary_chosen_retain_capacity == 0
    assert TEMPORARY_RETAIN_CARDS.key not in finished.power_stacks
    assert card.key not in finished.active_powers


def test_equilibrium_stacks_and_encodes_distinct_block_and_retain():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [EQUILIBRIUM.key, EQUILIBRIUM.upgrade.key, "BGStrike_B",
                  "BGDefend_B", "BGZap"]
    state.energy = 4
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.block == 7
    assert powered.power_stacks[TEMPORARY_RETAIN_CARDS.key] == 3
    assert ChooseRetainCards((0, 1, 2)) in legal_actions(step(powered, EndTurn()))
    for card, block, capacity in ((EQUILIBRIUM, 3, 1),
                                  (EQUILIBRIUM.upgrade, 4, 2)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.amount == math.log1p(block) for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(capacity) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_TEMP_CHOSEN_RETAIN
                   and token.resource == Resource.HAND_CARDS for token in tokens)
        assert any(token.kind == 54 and token.trigger == Trigger.END_TURN
                   for token in tokens)


def test_equilibrium_retain_power_expires_without_a_card_to_choose():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [EQUILIBRIUM.key]
    powered = step(state, PlayCard(0))
    assert powered.power_stacks[TEMPORARY_RETAIN_CARDS.key] == 1
    finished = step(powered, EndTurn())
    assert not finished.pending_retain_choice
    assert finished.temporary_chosen_retain_capacity == 0
    assert TEMPORARY_RETAIN_CARDS.key not in finished.power_stacks
    assert [token.effect_type for token in mechanic_tokens(EQUILIBRIUM)
            if token.effect_type][:2] == [
                EffectType.GAIN_BLOCK, EffectType.APPLY_POWER,
            ]
