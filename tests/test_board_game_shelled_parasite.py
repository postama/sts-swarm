"""Pinned sources: BGShelledParasite.java and BoardGame.java encounter lines."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import (ENEMIES, FUNGI_BEAST_VARIANTS,
                                                      SHELLED_PARASITE_VARIANTS)
from spire_rl.game.content.board_game.enemies.shelled_parasite import (
    make_shelled_parasite)
from spire_rl.game.content.board_game.powers import VULNERABLE_WATCH_PLAYER
from spire_rl.game.engine import _set_enemy_move_for_roll


def test_parasite_source_hp_and_move_sequence():
    assert {enemy.key for enemy in SHELLED_PARASITE_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in SHELLED_PARASITE_VARIANTS] == [18, 16]
    assert [move.key for move in SHELLED_PARASITE_VARIANTS[0].scripted_moves] == [
        "fell", "double_strike", "life_suck",
    ]
    assert SHELLED_PARASITE_VARIANTS[0].scripted_loop_start == 1
    for enemy in SHELLED_PARASITE_VARIANTS:
        assert [move.effects[0].target for move in enemy.scripted_moves] == [
            Target.PLAYER, Target.PLAYER, Target.ALL_PLAYERS]
    with pytest.raises(ValueError, match="ascension"):
        make_shelled_parasite(21)


def test_parasite_attack_block_and_vulnerable_cycle():
    state = new_game(deck=(), enemy=SHELLED_PARASITE_VARIANTS[0], player_hp=30)
    fell = step(state, EndTurn())
    assert (fell.player_hp, fell.enemy_block) == (26, 2)
    strike = step(fell, EndTurn())
    assert (strike.player_hp, strike.enemy_block, strike.player_vulnerable) == (
        23, 2, 1)
    suck = step(strike, EndTurn())
    assert suck.enemy_block == 2
    assert suck.enemy_move_index == 1


def test_parasite_blocked_second_hit_still_makes_next_hit_vulnerable():
    state = new_game(deck=(), enemy=SHELLED_PARASITE_VARIANTS[0], player_hp=30)
    fell = step(state, EndTurn())
    fell.block = 3
    blocked = step(fell, EndTurn())
    assert (blocked.player_hp, blocked.block, blocked.player_vulnerable) == (
        26, 0, 1)
    next_hit = step(blocked, EndTurn())
    assert (next_hit.player_hp, next_hit.player_vulnerable) == (22, 0)


def test_parasite_watcher_removes_vulnerable_before_fungi_attack():
    state = new_game(deck=(), enemies=(SHELLED_PARASITE_VARIANTS[1],
                                       FUNGI_BEAST_VARIANTS[2]), player_hp=20)
    state.switch_enemy(1)
    _set_enemy_move_for_roll(state, 3)  # Fungi's 2-damage attack.
    state.switch_enemy(0)
    first = step(state, EndTurn())
    assert first.player_hp == 14
    first.switch_enemy(1)
    _set_enemy_move_for_roll(first, 3)
    first.switch_enemy(0)
    second = step(first, EndTurn())
    assert second.player_hp == 9  # Parasite 3, then Fungi 2 without Vulnerable.
    assert second.player_vulnerable == 0
    second.switch_enemy(1)
    assert VULNERABLE_WATCH_PLAYER.key not in second.enemy_power_stacks


def test_parasite_does_not_watch_idle_fungi():
    state = new_game(deck=(), enemies=(SHELLED_PARASITE_VARIANTS[1],
                                       FUNGI_BEAST_VARIANTS[2]), player_hp=20)
    state.switch_enemy(1)
    _set_enemy_move_for_roll(state, 1)  # Fungi grows, no attack intent.
    state.switch_enemy(0)
    first = step(state, EndTurn())
    first.switch_enemy(1)
    _set_enemy_move_for_roll(first, 1)
    first.switch_enemy(0)
    second = step(first, EndTurn())
    assert second.player_vulnerable == 1
    second.switch_enemy(1)
    assert VULNERABLE_WATCH_PLAYER.key not in second.enemy_power_stacks


def test_parasite_model_input_contains_status_block_and_ally_watcher():
    tokens = mechanic_tokens(SHELLED_PARASITE_VARIANTS[0])
    assert any(token.effect_type == EffectType.APPLY_VULNERABLE
               and token.target == Target.PLAYER for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.target == Target.OTHER_ATTACKING_ENEMIES
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(SHELLED_PARASITE_VARIANTS[0]).shape == (64,)
