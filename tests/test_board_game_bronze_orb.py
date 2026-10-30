"""Pinned sources: monsters/bgcity/BGBronzeOrb.java and BGTheCity.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition, Target,
                           new_game, step)
from spire_rl.game.content.board_game.enemies import BRONZE_ORB_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.bronze_orb import make_bronze_orb
from spire_rl.game.engine import _resolve, _set_enemy_move_for_roll


def test_bronze_orb_source_patterns_are_registered():
    assert {enemy.key for enemy in BRONZE_ORB_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in BRONZE_ORB_VARIANTS] == [19] * 4
    assert [[move.key for move in enemy.moves] for enemy in BRONZE_ORB_VARIANTS] == [
        ["beam_3", "beam_dazed", "protect_automaton"],
        ["beam_3", "protect_automaton", "beam_dazed"],
        ["beam_dazed", "protect_automaton", "beam_3"],
        ["protect_automaton", "beam_3", "beam_dazed"],
    ]
    with pytest.raises(ValueError, match="unsupported"):
        make_bronze_orb("33D")


def test_bronze_orb_attacks_dazes_and_blocks_its_parent():
    state = new_game(deck=(), enemy=EnemyDefinition("parent", 30, 0),
                     player_hp=20)
    _resolve(state, Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                           enemy=BRONZE_ORB_VARIANTS[0]))
    state.switch_enemy(1)
    _set_enemy_move_for_roll(state, 1)
    state.switch_enemy(0)
    hit = step(state, EndTurn())
    assert hit.player_hp == 17
    hit.switch_enemy(1)
    _set_enemy_move_for_roll(hit, 3)
    hit.switch_enemy(0)
    dazed = step(hit, EndTurn())
    assert dazed.player_hp == 15
    assert "BGDazed" in (dazed.hand + dazed.draw_pile + dazed.discard_pile)
    dazed.switch_enemy(1)
    _set_enemy_move_for_roll(dazed, 5)
    dazed.switch_enemy(0)
    protected = step(dazed, EndTurn())
    assert protected.enemy_block == 3
    protected.switch_enemy(1)
    assert protected.enemy_block == 0


def test_bronze_orb_model_inputs_distinguish_parent_block_and_damage():
    tokens = mechanic_tokens(BRONZE_ORB_VARIANTS[0])
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.SUMMONER
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.PLAYER for token in tokens)


@pytest.mark.parametrize("orb,protect_roll", tuple(zip(
    BRONZE_ORB_VARIANTS, (5, 3, 3, 1))))
def test_bronze_orb_protect_face_blocks_summoner_in_every_pattern(
        orb, protect_roll):
    state = new_game(deck=(), enemy=EnemyDefinition("orb-parent", 30, 0))
    _resolve(state, Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF, enemy=orb))
    state.switch_enemy(1)
    _set_enemy_move_for_roll(state, protect_roll)
    state.switch_enemy(0)
    protected = step(state, EndTurn())
    assert protected.enemy_members[0].block == 3
    assert protected.enemy_members[1].block == 0


def test_bronze_orb_blocked_dazed_beam_still_adds_status():
    state = new_game(deck=(), enemy=BRONZE_ORB_VARIANTS[0], player_hp=20)
    _set_enemy_move_for_roll(state, 3)
    state.block = 2
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (20, 0)
    assert "BGDazed" in (after.hand + after.draw_pile + after.discard_pile)
