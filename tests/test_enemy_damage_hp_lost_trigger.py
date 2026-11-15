"""Damage and Poison both reduce HP, but only damage invokes onAttacked."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, PowerDefinition, Target, Trigger,
                           TriggeredEffect, new_game)
from spire_rl.game.definitions import EnemyDefinition, Resource
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("damage-hp-loss-test", (), (
    TriggeredEffect(Trigger.ENEMY_DAMAGE_HP_LOST, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.PLAYER),
    ), scale_with_trigger_amount=True),
))
ENEMY = EnemyDefinition("damage-hp-loss-enemy", 10, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=POWER),
))


def test_damage_hp_loss_trigger_counts_damage_after_block_and_hp_cap():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (7, 3)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 20, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (0, 10)


def test_damage_hp_loss_trigger_excludes_poison_hp_loss():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_poison = 2
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (8, 0)


def test_damage_hp_loss_trigger_encodes_hp_quantity_and_damage_cause():
    tokens = mechanic_tokens(POWER)
    assert any(token.trigger == Trigger.ENEMY_DAMAGE_HP_LOST for token in tokens)
    assert any(token.kind == 59 and token.resource == Resource.ENEMY_HP
               for token in tokens)
