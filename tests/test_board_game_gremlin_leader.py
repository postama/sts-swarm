"""Pinned sources: BGGremlinLeader.java, BGExordium.java, and its spawn action."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, GREMLIN_LEADER_VARIANTS
from spire_rl.game.content.board_game.enemies.gremlin_leader import make_gremlin_leader


def test_gremlin_leader_source_values_and_moves():
    assert {enemy.key for enemy in GREMLIN_LEADER_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in GREMLIN_LEADER_VARIANTS] == [30, 35, 40]
    assert [move.key for move in GREMLIN_LEADER_VARIANTS[0].scripted_moves] == [
        "encourage", "stab", "rally",
    ]
    assert [enemy.scripted_moves[0].effects[0].amount
            for enemy in GREMLIN_LEADER_VARIANTS] == [2, 3, 3]
    assert all(enemy.scripted_moves[0].effects[0].target == Target.ALL_PLAYERS
               and enemy.scripted_moves[1].effects[0].target == Target.ALL_PLAYERS
               for enemy in GREMLIN_LEADER_VARIANTS)
    with pytest.raises(ValueError, match="ascension"):
        make_gremlin_leader(21)


def test_leader_opening_pair_encouragement_stab_and_slot_refill():
    state = new_game(seed=4, deck=(), enemy=GREMLIN_LEADER_VARIANTS[0],
                     player_hp=30)
    initial = [(member.definition.key, member.summon_slot)
               for member in state.enemy_members[1:]]
    assert len(initial) == 2
    assert {slot for _, slot in initial} == {0, 1}
    for index in (1, 2):
        state.switch_enemy(index)
        state.enemy_hp = 0
    state.switch_enemy(0)
    encouraged = step(state, EndTurn())
    assert (encouraged.player_hp, encouraged.enemy_strength,
            encouraged.enemy_block) == (28, 1, 1)
    stabbed = step(encouraged, EndTurn())
    assert stabbed.player_hp == 22
    rallied = step(stabbed, EndTurn())
    assert rallied.player_hp == 22
    refilled = [(member.definition.key, member.summon_slot)
                for member in rallied.enemy_members[3:]]
    assert refilled == initial
    assert len(rallied.living_enemy_indices()) == 3


def test_leader_encourages_living_gremlins_before_they_attack():
    state = new_game(seed=4, deck=(), enemy=GREMLIN_LEADER_VARIANTS[0],
                     player_hp=50)
    assert state.enemy_members[1].definition.key == "BGGremlinSneaky"
    assert state.enemy_members[1].attack == 2
    after = step(state, EndTurn())
    assert after.player_hp == 45  # Leader 2, then strengthened Sneaky 3.
    assert all(member.strength == 1 and member.block == 1
               for member in after.enemy_members)


def test_ascension_twelve_rally_buffs_newly_refilled_gremlins():
    state = new_game(seed=3, deck=(), enemy=GREMLIN_LEADER_VARIANTS[2],
                     player_hp=50)
    for index in (1, 2):
        state.switch_enemy(index)
        state.enemy_hp = 0
    state.switch_enemy(0)
    state = step(step(step(state, EndTurn()), EndTurn()), EndTurn())
    assert state.enemy_strength == 2
    assert all(member.strength == 1 for member in state.enemy_members[3:])


def test_leader_model_inputs_include_slots_group_block_and_strength():
    tokens = mechanic_tokens(GREMLIN_LEADER_VARIANTS[2])
    assert any(token.kind == 170 and token.amount == math.log1p(2)
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.ALL_ENEMIES
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ALL_ENEMIES for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(GREMLIN_LEADER_VARIANTS[2]).shape == (64,)
