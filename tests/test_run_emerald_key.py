"""A won marked elite grants the Emerald Key after its Burn challenge."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ActKey, EffectType, EnemyDefinition, MapRoom, PlayCard, Resource,
                           RoomKind, RunMap, begin_combat, finish_combat,
                           move_to_map_room, new_run, step)
from spire_rl.game.content.board_game.cards import ANGER


MAP = RunMap((MapRoom("start", 0, RoomKind.COMBAT),
              MapRoom("marked", 1, RoomKind.ELITE, burning_elite=True),
              MapRoom("plain", 1, RoomKind.ELITE)),
             (("start", "marked"), ("start", "plain")), "start")


def _win(room: str):
    run = new_run((ANGER.key,), {ANGER.key: ANGER}, player_hp=10,
                  run_map=MAP)
    entered = move_to_map_room(run, room)
    combat = begin_combat(entered, EnemyDefinition("weak elite", 1, 0))
    won = step(combat, PlayCard(0))
    assert won.winner == "player"
    return entered, finish_combat(entered, won)


def test_only_marked_elite_win_grants_emerald_key():
    marked, rewarded = _win("marked")
    assert marked.act_keys == frozenset()
    assert rewarded.act_keys == frozenset({ActKey.EMERALD})
    _, ordinary = _win("plain")
    assert ordinary.act_keys == frozenset()


def test_map_input_exposes_key_reward_on_combat_win():
    marked = mechanic_tokens(MAP.room("marked"))
    assert any(token.kind == 254 and token.act_key == ActKey.EMERALD
               and token.resource == Resource.ACT_KEYS
               and token.amount == math.log1p(1) for token in marked)
    assert any(token.effect_type == EffectType.GAIN_ACT_KEY
               and token.act_key == ActKey.EMERALD
               and token.resource == Resource.ACT_KEYS for token in marked)
    assert not any(token.kind == 254
                   for token in mechanic_tokens(MAP.room("plain")))
