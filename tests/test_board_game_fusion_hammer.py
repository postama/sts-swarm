"""Fusion Hammer grants turn energy and disables Smith."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Trigger, new_game,
                           RoomKind, enter_room, new_run, rest_at_campfire,
                           smith_at_campfire, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import FUSION_HAMMER, RELICS


def test_fusion_hammer_grants_one_energy_at_each_turn_start():
    state = new_game(deck=(), relics=(FUSION_HAMMER,), enemy_attack=0)
    assert (state.energy, state.extra_energy_per_turn) == (4, 1)
    second = step(state, EndTurn())
    assert (second.turn, second.energy) == (2, 4)


def test_fusion_hammer_disables_smith_and_encodes_both_rules():
    state = enter_room(new_run((STRIKE_RED.key,), CARDS, player_hp=10,
                               relics=(FUSION_HAMMER,)), RoomKind.CAMPFIRE)
    with pytest.raises(ValueError, match="disabled"):
        smith_at_campfire(state, 0)
    assert state.deck == (STRIKE_RED.key,)
    assert RELICS[FUSION_HAMMER.key] is FUSION_HAMMER
    tokens = mechanic_tokens(FUSION_HAMMER)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN
               and token.resource == Resource.ENERGY for token in tokens)
    assert any(token.kind == 151 and token.trigger == Trigger.CAMPFIRE_SMITH
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)


def test_fusion_hammer_failed_smith_preserves_rest_action():
    state = enter_room(new_run((STRIKE_RED.key,), CARDS, player_hp=4,
                               player_max_hp=10,
                               relics=(FUSION_HAMMER,)), RoomKind.CAMPFIRE)
    with pytest.raises(ValueError, match="disabled"):
        smith_at_campfire(state, 0)
    assert not state.campfire_action_used
    rested = rest_at_campfire(state)
    assert rested.player_hp == 7
    assert rested.campfire_action_used
