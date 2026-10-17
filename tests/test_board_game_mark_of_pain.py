import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Trigger, new_game,
                           new_run, pay_relic, step)
from spire_rl.game.content.board_game.relics import MARK_OF_PAIN, RELICS


def test_mark_of_pain_clamps_high_hp_and_grants_energy_each_turn():
    state = new_game(deck=(), relics=(MARK_OF_PAIN,),
                     player_hp=8, player_max_hp=10, enemy_attack=0)
    assert (state.player_hp, state.player_max_hp, state.energy) == (6, 6, 4)
    next_turn = step(state, EndTurn())
    assert (next_turn.turn, next_turn.player_hp,
            next_turn.player_max_hp, next_turn.energy) == (2, 6, 6, 4)


def test_mark_of_pain_does_not_heal_when_setting_higher_maximum():
    state = new_game(deck=(), relics=(MARK_OF_PAIN,),
                     player_hp=3, player_max_hp=4, enemy_attack=0)
    assert (state.player_hp, state.player_max_hp, state.energy) == (3, 6, 4)


def test_mark_of_pain_is_registered_and_encodes_both_resources():
    assert RELICS[MARK_OF_PAIN.key] is MARK_OF_PAIN
    tokens = mechanic_tokens(MARK_OF_PAIN)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN
               and token.resource == Resource.ENERGY for token in tokens)
    assert any(token.effect_type == EffectType.SET_MAX_HP
               and token.resource == Resource.PLAYER_MAX_HP for token in tokens)


def test_mark_of_pain_cannot_be_given_as_event_payment():
    run = new_run((), {}, player_hp=10, relics=(MARK_OF_PAIN,))
    with pytest.raises(ValueError, match="cannot be used as payment"):
        pay_relic(run, 0)
    assert any(t.kind == 147 and t.resource == Resource.OWNED_RELICS
               for t in mechanic_tokens(MARK_OF_PAIN))
