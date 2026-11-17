"""Corrupt Heart's opening, damage budget, and buff cycle match the source."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import CORRUPT_HEART_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.corrupt_heart import make_corrupt_heart
from spire_rl.game.content.board_game.powers import BEAT_OF_DEATH, INVINCIBLE_ENEMY
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,hp,budget,status,buff_beat", (
    (0, 100, 50, "BGSlimed", 2),
    (11, 120, 60, "BGBurn", 3),
))
def test_heart_opening_then_repeating_attacks_and_buff(
        ascension, hp, budget, status, buff_beat):
    state = new_game(deck=(), enemy=make_corrupt_heart(ascension), player_hp=100)
    assert (state.enemy_hp, state.enemy_power_stacks[INVINCIBLE_ENEMY.key],
            state.enemy_power_stacks[BEAT_OF_DEATH.key]) == (hp, budget, 1)
    _resolve(state, Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY))
    assert state.enemy_weak == 0
    state = step(state, EndTurn())
    assert (state.player_weak, state.player_vulnerable) == (1, 1)
    assert sum(pile.count(status) for pile in
               (state.hand, state.draw_pile, state.discard_pile, state.exhaust_pile)) == 5
    for _ in range(3):
        state = step(state, EndTurn())
    assert state.enemy_strength == 2
    assert state.enemy_power_stacks[BEAT_OF_DEATH.key] == buff_beat
    assert INVINCIBLE_ENEMY.key not in state.enemy_power_stacks
    _resolve(state, Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY))
    assert state.enemy_weak == 1
    for _ in range(3):
        state = step(state, EndTurn())
    assert state.enemy_strength == 4
    assert state.enemy_power_stacks[BEAT_OF_DEATH.key] == (5 if ascension else 3)


@pytest.mark.parametrize("ascension,hp,budget", ((0, 100, 50), (11, 120, 60)))
def test_heart_invincible_limits_damage_until_buff(ascension, hp, budget):
    state = new_game(deck=(), enemy=make_corrupt_heart(ascension))
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert state.enemy_hp == hp - budget
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert state.enemy_hp == hp - budget


def test_heart_buff_removes_invincible_damage_budget():
    state = new_game(deck=(), enemy=CORRUPT_HEART_VARIANTS[0],
                     player_hp=100)
    for _ in range(4):
        state = step(state, EndTurn())
    assert INVINCIBLE_ENEMY.key not in state.enemy_power_stacks
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 100, Target.ENEMY))
    assert state.enemy_hp == 0
    assert state.terminal and state.winner == "player"


def test_heart_variants_encode_cycle_statuses_and_powers():
    assert {enemy.key for enemy in CORRUPT_HEART_VARIANTS} == {
        "BGCorruptHeart", "BGCorruptHeart_a11"}
    for enemy in CORRUPT_HEART_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert sum(token.kind == 22 for token in tokens) == 4
        assert any(token.kind == 34 for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_WEAK
                   and token.target == Target.ALL_PLAYERS for token in tokens)
        assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
                   and token.target == Target.ALL_PLAYERS for token in tokens)
        assert [effect.target for effect in enemy.scripted_moves[2].effects] == [
            Target.ALL_PLAYERS, Target.ALL_PLAYERS,
        ]
        assert any(token.effect_type == EffectType.REMOVE_POWER
                   and token.target == Target.ENEMY for token in tokens)
        assert SemanticEntityEncoder()(enemy).shape == (64,)


def test_heart_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_corrupt_heart(21)


def test_heart_printed_blood_shots_are_two_separate_hits():
    state = new_game(deck=(), enemy=CORRUPT_HEART_VARIANTS[0], player_hp=30)
    state.enemy_move_index = 2
    state.enemy_forced_move_index = 2
    state.block = 2
    state.enemy_strength = 1
    result = step(state, EndTurn())
    # Beat of Death consumes one Block; each 3-damage hit resolves separately.
    assert (result.player_hp, result.block) == (25, 0)
