import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, IllegalAction,
                           LockDieRoll, PotionDefinition, RelicDefinition, Resource,
                           SelectDieRoll, Target, Trigger, UsePotion,
                           UseRelic, legal_actions, new_game, step)
from spire_rl.game.definitions import EnemyDefinition, EnemyMove


SELECTOR = PotionDefinition("test-die-selector", (
    Effect(EffectType.SELECT_DIE_ROLL, 6, Target.SELF),
))
REROLLER = RelicDefinition("test-reroller", (), active_effects=(
    Effect(EffectType.REROLL_DIE, 0, Target.SELF),
), active_uses_per_combat=1)
ENEMY = EnemyDefinition("test-die-enemy", 20, 0, moves=(
    EnemyMove("low", (1, 2, 3), (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
    EnemyMove("high", (4, 5, 6), (Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),)),
))


def test_select_die_roll_changes_result_and_consumes_potion_on_lock():
    state = new_game(seed=4, deck=(), potions=(SELECTOR,), enemy_attack=0)
    assert state.enemy_roll == state.initial_die_roll == 3
    assert not state.die_roll_locked
    assert SelectDieRoll(6) in legal_actions(state)
    assert UsePotion(0) not in legal_actions(state)
    selected = step(state, SelectDieRoll(6))
    assert selected.enemy_roll == 6
    assert selected.initial_die_roll == 3
    assert selected.potions == [SELECTOR]
    with pytest.raises(IllegalAction):
        step(selected, EndTurn())
    locked = step(selected, LockDieRoll())
    assert locked.potions == []
    assert locked.die_roll_locked
    assert step(locked, EndTurn()).die_roll_locked


def test_unchanged_selected_roll_does_not_consume_potion():
    state = new_game(seed=4, deck=(), potions=(SELECTOR,), enemy_attack=0)
    selected = step(state, SelectDieRoll(6))
    reverted = step(selected, SelectDieRoll(3))
    locked = step(reverted, LockDieRoll())
    assert locked.potions == [SELECTOR]
    assert not step(locked, EndTurn()).die_roll_locked


def test_selected_roll_updates_enemy_move_before_lock():
    state = new_game(seed=4, deck=(), potions=(SELECTOR,), enemy=ENEMY)
    assert (state.enemy_roll, state.enemy_attack) == (3, 1)
    selected = step(state, SelectDieRoll(6))
    assert (selected.enemy_roll, selected.enemy_attack) == (6, 4)
    result = step(step(selected, LockDieRoll()), EndTurn())
    assert result.player_hp == state.player_hp - 4


def test_reroll_replaces_original_result_before_potion_is_charged():
    state = new_game(seed=4, deck=(), potions=(SELECTOR,),
                     relics=(REROLLER,), enemy_attack=0)
    selected = step(state, SelectDieRoll(6))
    rerolled = step(selected, UseRelic(0))
    assert (rerolled.initial_die_roll, rerolled.enemy_roll) == (6, 6)
    assert step(rerolled, LockDieRoll()).potions == [SELECTOR]


def test_die_selector_encoder_marks_roll_choice_and_phase():
    tokens = mechanic_tokens(SELECTOR)
    assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.SELECT_DIE_ROLL)
    assert effect.resource == Resource.DIE_ROLL
    assert effect.amount == math.log1p(6)
    with pytest.raises(ValueError, match="six faces"):
        Effect(EffectType.SELECT_DIE_ROLL, 1, Target.SELF)
