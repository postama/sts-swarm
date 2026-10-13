"""Enemy damage budgets are spent on HP damage after Block."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, PowerDefinition, Resource, Target, new_game
from spire_rl.game.engine import _resolve


BUDGET = PowerDefinition("test-enemy-hp-budget", (), enemy_hp_loss_budget=True,
                         reapply_stacks=1)


def test_budget_counts_hp_damage_across_hits_after_block():
    state = new_game(deck=(), enemy_hp=10)
    _resolve(state, Effect(EffectType.APPLY_POWER, 4, Target.ENEMY, power=BUDGET))
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY))
    assert (state.enemy_block, state.enemy_hp, state.enemy_power_stacks[BUDGET.key]) == (0, 9, 3)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_power_stacks[BUDGET.key]) == (6, 0)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_power_stacks[BUDGET.key]) == (6, 0)


def test_poison_bypasses_budget_and_reapplication_resets_it():
    state = new_game(deck=(), enemy_hp=10)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=BUDGET))
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY))
    _resolve(state, Effect(EffectType.APPLY_POISON, 2, Target.ENEMY))
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_power_stacks[BUDGET.key]) == (6, 0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.ENEMY, power=BUDGET))
    assert state.enemy_power_stacks[BUDGET.key] == 1
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_power_stacks[BUDGET.key]) == (5, 0)


def test_budget_exposes_block_then_hp_relation_to_encoder():
    tokens = mechanic_tokens(BUDGET)
    assert any(token.kind == 130 and token.resource == Resource.ENEMY_BLOCK for token in tokens)
    assert any(token.kind == 131 and token.resource == Resource.ENEMY_HP for token in tokens)
    assert any(token.kind == 132 for token in tokens)
    assert SemanticEntityEncoder()(BUDGET).shape == (64,)
