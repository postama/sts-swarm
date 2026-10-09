import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseRetainCards, Effect, EffectType,
                           EndTurn, PowerDefinition, Resource, Target, new_game,
                           step, legal_actions)
from spire_rl.game.engine import _resolve


CARDS = {
    "ordinary": CardDefinition("ordinary", 0, ()),
    "ethereal": CardDefinition("ethereal", 0, (), ethereal=True),
    "self-retain": CardDefinition("self-retain", 0, (), retain=True),
}


def test_chosen_retain_pauses_end_turn_then_keeps_selected_and_innate_cards():
    state = new_game(deck=(), cards=CARDS, enemy_attack=2, hand_size=1)
    state.hand = ["ordinary", "ethereal", "self-retain"]
    _resolve(state, Effect(EffectType.GAIN_CHOSEN_RETAIN, 1, Target.SELF))
    pending = step(state, EndTurn())
    assert pending.pending_retain_choice
    assert pending.turn == state.turn
    assert pending.player_hp == state.player_hp
    assert legal_actions(pending) == (ChooseRetainCards(),
                                      ChooseRetainCards((0,)),
                                      ChooseRetainCards((1,)))
    finished = step(pending, ChooseRetainCards((1,)))
    assert not finished.pending_retain_choice
    assert finished.player_hp == state.player_hp - 2
    assert finished.turn == state.turn + 1
    assert finished.hand[:2] == ["ethereal", "self-retain"]
    assert finished.retained_hand_indices == {0, 1}
    assert "ethereal" not in finished.exhaust_pile
    assert pending.hand == ["ordinary", "ethereal", "self-retain"]


def test_chosen_retain_can_decline_and_stacks_up_to_capacity():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = ["ordinary", "ethereal"]
    _resolve(state, Effect(EffectType.GAIN_CHOSEN_RETAIN, 2, Target.SELF))
    pending = step(state, EndTurn())
    assert ChooseRetainCards((0, 1)) in legal_actions(pending)
    declined = step(pending, ChooseRetainCards())
    assert declined.retained_hand_indices == set()
    assert "ethereal" in declined.exhaust_pile


def test_chosen_retain_is_typed_model_input():
    power = PowerDefinition("retain", (Effect(EffectType.GAIN_CHOSEN_RETAIN, 2,
                                              Target.SELF),))
    tokens = mechanic_tokens(power)
    assert any(token.effect_type == EffectType.GAIN_CHOSEN_RETAIN and
               token.resource == Resource.HAND_CARDS for token in tokens)
    assert SemanticEntityEncoder()(power).shape == (64,)
    with pytest.raises(ValueError, match="chosen retain"):
        Effect(EffectType.GAIN_CHOSEN_RETAIN, 0, Target.SELF)
