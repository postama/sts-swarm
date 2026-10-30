"""Byrd's Flight, die pattern, multi-hit Peck, and Strength interaction."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.enemies import BYRD_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.byrd import make_byrd
from spire_rl.game.content.board_game.powers import FLIGHT


def test_byrd_patterns_and_prebattle_flight():
    assert len(BYRD_VARIANTS) == 4
    assert {enemy.key for enemy in BYRD_VARIANTS} == {
        "BGByrd_S13_4", "BGByrd_S31_4", "BGByrd_31S_4", "BGByrd_1S3_5"}
    for enemy in BYRD_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert [move.rolls for move in enemy.moves] == [
            (1, 2), (3, 4), (5, 6)]
        state = new_game(deck=(), enemy=enemy)
        assert state.enemy_hp == enemy.hp
        assert state.enemy_power_stacks[FLIGHT.key] == 1


def test_byrd_peck_has_two_separate_hits_after_strength_gain():
    state = new_game(deck=(), enemy=BYRD_VARIANTS[0], player_hp=12)
    state.enemy_move_index = 0  # S in S13
    strengthened = step(state, EndTurn())
    assert strengthened.enemy_strength == 1
    strengthened.enemy_move_index = 1  # 1 in S13
    pecked = step(strengthened, EndTurn())
    assert pecked.player_hp == 8
    assert strengthened.player_hp == 12


def test_byrd_swoop_and_encoder():
    state = new_game(deck=(), enemy=BYRD_VARIANTS[1], player_hp=12)
    state.enemy_move_index = 1  # 3 in S31
    swooped = step(state, EndTurn())
    assert swooped.player_hp == 9
    tokens = mechanic_tokens(BYRD_VARIANTS[1])
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens) >= 3
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)


def test_byrd_rejects_unsourced_patterns():
    with pytest.raises(ValueError, match="pattern"):
        make_byrd("111")


def test_byrd_strengthened_peck_consumes_block_across_two_hits():
    state = new_game(deck=(), enemy=BYRD_VARIANTS[0], player_hp=12)
    state.enemy_move_index = 0
    strengthened = step(state, EndTurn())
    strengthened.enemy_move_index = 1
    strengthened.block = 1
    pecked = step(strengthened, EndTurn())
    assert pecked.player_hp == 9
    assert pecked.block == 0


def test_byrd_flight_caps_large_attack_before_hp_loss():
    attack = CardDefinition("byrd-attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
    ))
    state = new_game(deck=(attack.key,), cards={attack.key: attack},
                     hand_size=1, enemy=BYRD_VARIANTS[0])
    attacked = step(state, PlayCard(0))
    assert attacked.enemy_hp == state.enemy_hp - 1
    assert attacked.enemy_power_stacks[FLIGHT.key] == 1
