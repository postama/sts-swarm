"""Solo Ruby Key recall consumes the same campfire action as Rest or Smith."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, EffectType, Resource, RoomKind, enter_room,
                           new_run, recall_at_campfire, rest_at_campfire,
                           smith_at_campfire)
from spire_rl.game.campfire import CAMPFIRE_RECALL
from spire_rl.game.content.board_game.relics import COFFEE_DRIPPER, FUSION_HAMMER


def test_recall_takes_key_and_spends_action_without_rest_or_smith():
    state = new_run((), {}, player_hp=8, player_max_hp=10,
                    relics=(COFFEE_DRIPPER, FUSION_HAMMER))
    with pytest.raises(ValueError, match="unused campfire"):
        recall_at_campfire(state)
    at_fire = enter_room(state, RoomKind.CAMPFIRE)
    recalled = recall_at_campfire(at_fire)
    assert recalled.act_keys == frozenset({ActKey.RUBY})
    assert recalled.campfire_action_used
    assert recalled.player_hp == at_fire.player_hp == 8
    assert recalled.deck == at_fire.deck == ()
    with pytest.raises(ValueError, match="unused campfire"):
        rest_at_campfire(recalled)
    with pytest.raises(ValueError, match="unused campfire"):
        smith_at_campfire(recalled, 0)
    with pytest.raises(ValueError, match="unused campfire"):
        recall_at_campfire(recalled)
    next_fire = enter_room(recalled, RoomKind.CAMPFIRE)
    with pytest.raises(ValueError, match="already owned"):
        recall_at_campfire(next_fire)
    assert at_fire.act_keys == frozenset()


def test_recall_definition_exposes_action_cost_and_key_gain():
    tokens = mechanic_tokens(CAMPFIRE_RECALL)
    assert any(token.kind == 255 and token.room_kind == RoomKind.CAMPFIRE
               and token.resource == Resource.RUN_ROOM for token in tokens)
    assert any(token.kind == 256 and token.resource == Resource.CAMPFIRE_ACTIONS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ACT_KEY
               and token.resource == Resource.ACT_KEYS
               and token.act_key == ActKey.RUBY for token in tokens)
    assert SemanticEntityEncoder()(CAMPFIRE_RECALL).shape == (64,)
