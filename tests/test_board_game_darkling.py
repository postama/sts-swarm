"""Pinned source: monsters/bgbeyond/BGDarkling.java and BoardGame.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import DARKLING_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.darkling import make_darkling
from spire_rl.game.content.board_game.powers import REGROW
from spire_rl.game.engine import _set_enemy_move_for_roll


STRIKE = CardDefinition("darkling_test_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 12, Target.ENEMY),
))


def test_darkling_patterns_and_prebattle_regrow_match_source():
    assert {enemy.key for enemy in DARKLING_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in DARKLING_VARIANTS] == [8] * 4
    assert [[move.key for move in enemy.moves] for enemy in DARKLING_VARIANTS[:3]] == [
        ["chomp", "harden", "nip"], ["nip", "chomp", "harden"],
        ["harden", "nip", "chomp"],
    ]
    assert [move.key for move in DARKLING_VARIANTS[3].scripted_moves] == [
        "harden", "chomp"]
    with pytest.raises(ValueError, match="unsupported"):
        make_darkling("S2S")


def test_darkling_moves_have_distinct_hit_order_and_block_without_nip_healing():
    state = new_game(deck=(), enemy=DARKLING_VARIANTS[0], player_hp=20)
    _set_enemy_move_for_roll(state, 1)
    chomped = step(state, EndTurn())
    assert chomped.player_hp == 16
    _set_enemy_move_for_roll(chomped, 3)
    hardened = step(chomped, EndTurn())
    assert (hardened.enemy_block, hardened.enemy_strength) == (3, 1)
    hardened.enemy_hp = 5
    _set_enemy_move_for_roll(hardened, 5)
    nipped = step(hardened, EndTurn())
    assert (nipped.enemy_hp, nipped.player_hp) == (5, 12)


@pytest.mark.parametrize("pattern,expected", (
    ("2S3", ("chomp", "harden", "nip")),
    ("32S", ("nip", "chomp", "harden")),
    ("S32", ("harden", "nip", "chomp")),
))
def test_darkling_die_faces_select_each_pattern_move(pattern, expected):
    enemy = make_darkling(pattern)
    for group, key in enumerate(expected):
        for roll in (group * 2 + 1, group * 2 + 2):
            state = new_game(deck=(), enemy=enemy)
            _set_enemy_move_for_roll(state, roll)
            assert enemy.moves[state.enemy_move_index].key == key
            assert state.enemy_attack == {
                "harden": 0, "chomp": 4, "nip": 3}[key]


def test_darkling_group_revival_then_simultaneous_defeat():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE},
                     enemies=DARKLING_VARIANTS[:2], player_hp=30)
    state.hand = [STRIKE.key]
    down = step(state, PlayCard(0))
    assert down.enemy_half_dead and not down.terminal
    revived = step(down, EndTurn())
    assert (revived.enemy_hp, revived.enemy_half_dead) == (4, False)
    revived.hand = [STRIKE.key, STRIKE.key]
    first_down = step(revived, PlayCard(0))
    finished = step(first_down, PlayCard(0, enemy_index=1))
    assert finished.terminal and finished.winner == "player"


def test_darkling_model_inputs_include_regrow_hp_and_multihit():
    tokens = mechanic_tokens(DARKLING_VARIANTS[0])
    assert any(token.kind == 163 and token.trigger == Trigger.ROUND_END
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(4) for token in tokens)
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.amount == math.log1p(2) for token in tokens) >= 2
    assert DARKLING_VARIANTS[0].prebattle_effects[0].power is REGROW
    assert not any(token.effect_type == EffectType.HEAL for token in tokens)
