"""Coffee Dripper grants energy but disables ordinary campfire Rest."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Trigger, new_game,
                           RoomKind, enter_room, new_run, rest_at_campfire,
                           smith_at_campfire, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import COFFEE_DRIPPER, RELICS


def test_coffee_dripper_grants_one_energy_each_turn():
    state = new_game(deck=(), relics=(COFFEE_DRIPPER,), enemy_attack=0)
    assert (state.energy, state.extra_energy_per_turn) == (4, 1)
    second_turn = step(state, EndTurn())
    assert (second_turn.turn, second_turn.energy) == (2, 4)


def test_coffee_dripper_disables_rest_and_encodes_both_rules():
    state = enter_room(new_run((), {}, player_hp=3, player_max_hp=10,
                               relics=(COFFEE_DRIPPER,)), RoomKind.CAMPFIRE)
    with pytest.raises(ValueError, match="disabled"):
        rest_at_campfire(state)
    assert state.player_hp == 3
    assert RELICS[COFFEE_DRIPPER.key] is COFFEE_DRIPPER
    tokens = mechanic_tokens(COFFEE_DRIPPER)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN
               and token.resource == Resource.ENERGY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 150 and token.trigger == Trigger.CAMPFIRE_REST
               and token.resource == Resource.PLAYER_HP for token in tokens)


def test_coffee_dripper_still_allows_smithing_at_campfire():
    state = enter_room(new_run((STRIKE_RED.key,), CARDS, player_hp=3,
                               relics=(COFFEE_DRIPPER,)), RoomKind.CAMPFIRE)
    upgraded = smith_at_campfire(state, 0)
    assert upgraded.deck == (STRIKE_RED.upgrade.key,)
    assert upgraded.player_hp == 3
