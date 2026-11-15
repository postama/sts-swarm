"""Transient's Shift grants Block for damage caused enemy HP loss."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, Target, Trigger, new_game
from spire_rl.game.content.board_game.powers import POWERS, SHIFTING
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve


ENEMY = EnemyDefinition("test-shifting-holder", 10, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SHIFTING),))


def test_shifting_uses_actual_hp_loss_and_works_on_killing_hit():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (7, 3)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 20, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (0, 10)


def test_shifting_does_not_gain_block_from_poison_hp_loss():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_poison = 2
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (8, 0)


def test_shifting_encodes_hp_loss_to_player_block():
    assert POWERS[SHIFTING.key] is SHIFTING
    tokens = mechanic_tokens(SHIFTING)
    assert any(token.trigger == Trigger.ENEMY_DAMAGE_HP_LOST for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.PLAYER for token in tokens)
