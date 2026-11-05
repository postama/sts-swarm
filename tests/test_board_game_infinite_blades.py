import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardExcessShiv, EffectType, EndTurn, PlayCard,
                           Resource, Trigger, UseShiv, legal_actions, new_game,
                           step)
from spire_rl.game.content.board_game.cards import CARDS, INFINITE_BLADES
from spire_rl.game.content.board_game.powers import INFINITE_BLADES as INFINITE_BLADES_POWER


@pytest.mark.parametrize("key,stacks", (("BGInfinite Blades", 1),
                                        ("BGInfinite Blades+", 2)))
def test_infinite_blades_card_grants_power_and_delays_shivs_until_next_turn(key, stacks):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key]
    played = step(state, PlayCard(0))
    assert (played.energy, played.shivs, played.power_stacks[INFINITE_BLADES_POWER.key]) == (
        state.energy - 1, 0, stacks)
    next_turn = step(played, EndTurn())
    assert (next_turn.shivs, next_turn.active_powers) == (stacks, [key])


def test_infinite_blades_card_registered_and_encodes_shiv_turn_trigger():
    assert CARDS[INFINITE_BLADES.key] is INFINITE_BLADES
    assert CARDS[INFINITE_BLADES.upgrade.key] is INFINITE_BLADES.upgrade
    for card in (INFINITE_BLADES, INFINITE_BLADES.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.TURN_START for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_SHIV and
                   token.resource == Resource.SHIVS for token in tokens)


def test_two_infinite_blades_cards_stack_the_same_power():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [INFINITE_BLADES.key, INFINITE_BLADES.upgrade.key]
    first = step(state, PlayCard(0))
    both = step(first, PlayCard(0))
    assert both.power_stacks[INFINITE_BLADES_POWER.key] == 3
    assert both.active_powers == [INFINITE_BLADES.key,
                                  INFINITE_BLADES.upgrade.key]
    assert step(both, EndTurn()).shivs == 3


def test_infinite_blades_power_grants_shivs_at_each_later_turn_start():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [INFINITE_BLADES.key]
    powered = step(state, PlayCard(0))
    first_turn = step(powered, EndTurn())
    second_turn = step(first_turn, EndTurn())
    assert (first_turn.shivs, second_turn.shivs) == (1, 2)
    assert second_turn.power_stacks[INFINITE_BLADES_POWER.key] == 1


def test_infinite_blades_power_prompts_for_excess_shiv_tokens():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [INFINITE_BLADES.upgrade.key] * 3
    for _ in range(3):
        state = step(state, PlayCard(0))
    next_turn = step(state, EndTurn())
    assert next_turn.shivs == 6
    assert DiscardExcessShiv() in legal_actions(next_turn)
    assert UseShiv(0) in legal_actions(next_turn)
    assert step(next_turn, DiscardExcessShiv()).shivs == 5
