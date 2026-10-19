"""The source's emerald elite map token adds two temporary Burns to combat."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, Effect, EffectType, EnemyDefinition, MapRoom,
                           Resource, RoomKind, RunMap, Target, begin_combat,
                           move_to_map_room, new_game, new_run)
from spire_rl.game.content.board_game.cards import ANGER, BURN
from spire_rl.game.run_map import BURNING_ELITE_EFFECT


MAP = RunMap((MapRoom("start", 0, RoomKind.COMBAT),
              MapRoom("marked", 1, RoomKind.ELITE, burning_elite=True),
              MapRoom("plain", 1, RoomKind.ELITE)),
             (("start", "marked"), ("start", "plain")), "start")


def test_marked_elite_adds_burns_after_opening_draw_only_for_that_room():
    run = new_run((ANGER.key,), {ANGER.key: ANGER}, player_hp=10,
                  run_map=MAP)
    marked = move_to_map_room(run, "marked")
    combat = begin_combat(marked, EnemyDefinition("dummy", 10, 0), seed=7)
    assert combat.draw_pile.count(BURN.key) == 2
    assert BURN.key not in combat.hand
    assert combat.cards[BURN.key] == BURN
    assert marked.deck == run.deck == (ANGER.key,)
    plain = begin_combat(move_to_map_room(run, "plain"),
                         EnemyDefinition("dummy", 10, 0), seed=7)
    assert BURN.key not in plain.draw_pile


def test_random_draw_insertion_is_shared_deterministic_and_encoded():
    one = new_game(seed=7, deck=(ANGER.key,) * 8,
                   cards={ANGER.key: ANGER},
                   post_start_effects=(BURNING_ELITE_EFFECT,))
    two = new_game(seed=7, deck=(ANGER.key,) * 8,
                   cards={ANGER.key: ANGER},
                   post_start_effects=(BURNING_ELITE_EFFECT,))
    assert one.draw_pile == two.draw_pile
    assert len(one.draw_pile) == 7
    assert one.draw_pile.count(BURN.key) == 2
    tokens = mechanic_tokens(MAP.room("marked"))
    assert any(token.kind == 252 and token.act_key == ActKey.EMERALD
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_RANDOM
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.kind == 253 and token.resource == Resource.MAP_PATHS
               and token.amount == math.log1p(1) for token in tokens)
    assert tokens == mechanic_tokens(MapRoom("renamed", 1, RoomKind.ELITE,
                                            burning_elite=True))
    assert SemanticEntityEncoder()(MAP.room("marked")).shape == (64,)
    assert not any(token.effect_type == EffectType.ADD_TO_DRAW_RANDOM
                   for token in mechanic_tokens(MAP.room("plain")))
    with pytest.raises(ValueError, match="random draw-pile generation"):
        Effect(EffectType.ADD_TO_DRAW_RANDOM, 0, Target.PLAYER, card=BURN)
    with pytest.raises(ValueError, match="burning elite marker"):
        MapRoom("invalid", 0, RoomKind.COMBAT, burning_elite=True)
