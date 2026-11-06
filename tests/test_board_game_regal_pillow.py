"""Regal Pillow adds 3 HP to the board-game Rest action."""

from math import log1p

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, Trigger, enter_room,
                           new_run, pay_relic, rest_at_campfire)
from spire_rl.game.content.board_game.relics import RELICS


REGAL_PILLOW = RELICS["BGRegal Pillow"]


def test_regal_pillow_adds_three_to_base_rest_and_caps_at_max_hp():
    state = enter_room(new_run((), {}, player_hp=2, player_max_hp=10,
                               relics=(REGAL_PILLOW,)), RoomKind.CAMPFIRE)
    assert rest_at_campfire(state).player_hp == 8
    near_full = enter_room(new_run((), {}, player_hp=7, player_max_hp=10,
                                   relics=(REGAL_PILLOW,)), RoomKind.CAMPFIRE)
    assert rest_at_campfire(near_full).player_hp == 10


def test_regal_pillow_model_input_carries_rest_trigger_and_heal_amount():
    tokens = mechanic_tokens(REGAL_PILLOW)
    assert any(token.trigger == Trigger.CAMPFIRE_REST for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP
               and token.amount == log1p(3) for token in tokens)
    assert REGAL_PILLOW.triggered_effects[0].effects[0].amount == 3
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(REGAL_PILLOW).shape == (16,)


def test_regal_pillow_bonus_requires_ownership_when_resting():
    state = new_run((), {}, player_hp=2, player_max_hp=10,
                    relics=(REGAL_PILLOW,))
    state = pay_relic(state, 0)
    state = enter_room(state, RoomKind.CAMPFIRE)
    assert rest_at_campfire(state).player_hp == 5
