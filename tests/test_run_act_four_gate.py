"""Normal Act IV entry requires Ruby, Sapphire, and Emerald keys."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, EnemyDefinition, MapRoom, PlayCard,
                           Resource, RoomKind, RunMap, RunRegion,
                           advance_region, begin_combat, finish_combat,
                           move_to_map_room, new_run, step)
from spire_rl.game.act_keys import ACT_FOUR_GATE, ActFourGate
from spire_rl.game.content.board_game.cards import ANGER


@pytest.mark.parametrize("keys", (
    frozenset(),
    frozenset({ActKey.RUBY}),
    frozenset({ActKey.RUBY, ActKey.SAPPHIRE}),
    frozenset({ActKey.RUBY, ActKey.EMERALD}),
    frozenset({ActKey.SAPPHIRE, ActKey.EMERALD}),
))
def test_ending_refuses_incomplete_key_set(keys):
    run = new_run((), {}, player_hp=10,
                  region=RunRegion.BEYOND, act_keys=keys)
    with pytest.raises(ValueError, match="all three Act keys"):
        advance_region(run, RunRegion.ENDING)


def test_marked_elite_can_complete_set_and_open_ending():
    map_ = RunMap((MapRoom("start", 0, RoomKind.COMBAT),
                   MapRoom("marked", 1, RoomKind.ELITE, burning_elite=True)),
                  (("start", "marked"),), "start")
    run = new_run((ANGER.key,), {ANGER.key: ANGER}, player_hp=10,
                  region=RunRegion.BEYOND, run_map=map_,
                  act_keys=frozenset({ActKey.RUBY, ActKey.SAPPHIRE}))
    entered = move_to_map_room(run, "marked")
    won = step(begin_combat(entered, EnemyDefinition("elite", 1, 0)),
               PlayCard(0))
    rewarded = finish_combat(entered, won)
    assert rewarded.act_keys == frozenset(ActKey)
    ending = advance_region(rewarded, RunRegion.ENDING)
    assert ending.region == RunRegion.ENDING
    assert ending.act_keys == frozenset(ActKey)


def test_gate_input_exposes_each_required_key_and_destination():
    tokens = mechanic_tokens(ACT_FOUR_GATE)
    assert any(token.kind == 259 and token.resource == Resource.RUN_REGION
               and token.amount == math.log1p(int(RunRegion.ENDING))
               for token in tokens)
    assert {token.act_key for token in tokens if token.kind == 260} == set(ActKey)
    assert all(token.resource == Resource.ACT_KEYS
               for token in tokens if token.kind == 260)
    assert SemanticEntityEncoder()(ACT_FOUR_GATE).shape == (64,)
    with pytest.raises(ValueError, match="all three keys"):
        ActFourGate(required_keys=frozenset({ActKey.RUBY}))
