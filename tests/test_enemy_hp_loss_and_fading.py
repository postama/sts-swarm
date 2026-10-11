"""Enemy HP loss is quantitative; Fading counts enemy turns."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PowerDefinition, Target,
                           Trigger, TriggeredEffect, new_game, step)
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve


SHIFT = PowerDefinition("test-shift", (), (
    TriggeredEffect(Trigger.ENEMY_HP_LOST, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.PLAYER),
    ), scale_with_trigger_amount=True),
))
FADING = PowerDefinition("test-fading", (), defeat_enemy_when_stacks_expire=True)
ENEMY = EnemyDefinition("test-shifting-enemy", 10, 1, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SHIFT),
))


def test_shift_uses_hp_lost_after_enemy_block():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert (state.enemy_block, state.enemy_hp, state.block) == (0, 7, 3)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 20, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (0, 10)


def test_poison_hp_loss_also_triggers_shift():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_poison = 2
    result = step(state, EndTurn())
    assert result.enemy_hp == 8
    assert result.player_hp == 30  # Shift's Block absorbs the attack.


def test_fading_defeats_after_exact_enemy_turn_count():
    enemy = EnemyDefinition("test-fading-enemy", 10, 1, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=FADING),))
    state = new_game(deck=(), enemy=enemy, player_hp=10)
    first = step(state, EndTurn())
    assert (first.enemy_hp, first.enemy_power_stacks[FADING.key]) == (10, 1)
    second = step(first, EndTurn())
    assert (second.enemy_hp, second.winner, second.player_hp) == (0, "player", 8)


def test_hp_loss_and_fading_encode_resource_and_timing():
    shift_tokens = mechanic_tokens(SHIFT)
    assert any(token.trigger == Trigger.ENEMY_HP_LOST for token in shift_tokens)
    assert any(token.kind == 59 and token.resource == 8 for token in shift_tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.PLAYER for token in shift_tokens)
    fading_tokens = mechanic_tokens(FADING)
    assert any(token.kind == 109 and token.trigger == Trigger.ENEMY_TURN_END
               for token in fading_tokens)
    assert SemanticEntityEncoder()(SHIFT).shape == (64,)
    assert SemanticEntityEncoder()(FADING).shape == (64,)
