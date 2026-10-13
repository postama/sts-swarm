"""BGInvinciblePower follows the pinned board-game mod's decrementBlock patch."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.content.board_game.powers import INVINCIBLE_ENEMY, POWERS
from spire_rl.game.engine import _resolve


def test_heart_budget_limits_cumulative_post_block_damage():
    state = new_game(deck=(), enemy_hp=100)
    _resolve(state, Effect(EffectType.APPLY_POWER, 50, Target.ENEMY,
                           power=INVINCIBLE_ENEMY))
    state.enemy_block = 5
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 35, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_block,
            state.enemy_power_stacks[INVINCIBLE_ENEMY.key]) == (70, 0, 20)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 30, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_power_stacks[INVINCIBLE_ENEMY.key]) == (50, 0)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 30, Target.ENEMY))
    assert state.enemy_hp == 50


def test_reapplication_sets_one_remaining_damage_and_power_encodes_rule():
    assert POWERS[INVINCIBLE_ENEMY.key] is INVINCIBLE_ENEMY
    state = new_game(deck=(), enemy_hp=100)
    _resolve(state, Effect(EffectType.APPLY_POWER, 60, Target.ENEMY,
                           power=INVINCIBLE_ENEMY))
    _resolve(state, Effect(EffectType.APPLY_POWER, 60, Target.ENEMY,
                           power=INVINCIBLE_ENEMY))
    assert state.enemy_power_stacks[INVINCIBLE_ENEMY.key] == 1
    assert {130, 131, 132, 136}.issubset({token.kind for token in mechanic_tokens(INVINCIBLE_ENEMY)})
    assert SemanticEntityEncoder()(INVINCIBLE_ENEMY).shape == (64,)


def test_invincible_rejects_weak_even_after_damage_budget_runs_out():
    state = new_game(deck=(), enemy_hp=100)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=INVINCIBLE_ENEMY))
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY))
    _resolve(state, Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY))
    assert state.enemy_power_stacks[INVINCIBLE_ENEMY.key] == 0
    assert state.enemy_weak == 0
