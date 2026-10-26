import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, LockDieRoll, Resource, SelectDieRoll,
                           Trigger, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import GAMBLERS_BREW, POTIONS
from spire_rl.game.content.board_game.powers import INVINCIBLE_PLAYER
from spire_rl.game.content.board_game.relics import INCENSE_BURNER, THE_ABACUS


def test_gamblers_brew_changes_die_before_incense_burner_and_is_consumed():
    state = new_game(seed=4, deck=(), potions=(GAMBLERS_BREW,),
                     relics=(INCENSE_BURNER,), enemy_attack=0)
    assert state.enemy_roll == 3
    assert state.player_hp_loss_cap_remaining is None
    assert SelectDieRoll(6) in legal_actions(state)
    assert UsePotion(0) not in legal_actions(state)
    selected = step(state, SelectDieRoll(6))
    assert selected.potions == [GAMBLERS_BREW]
    locked = step(selected, LockDieRoll())
    assert locked.potions == []
    assert locked.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert locked.player_hp_loss_cap_remaining == 1


def test_gamblers_brew_is_retained_if_original_die_result_is_accepted():
    state = new_game(seed=4, deck=(), potions=(GAMBLERS_BREW,), enemy_attack=0)
    locked = step(step(state, SelectDieRoll(6)), SelectDieRoll(3))
    assert step(locked, LockDieRoll()).potions == [GAMBLERS_BREW]


def test_abacus_takes_priority_over_gamblers_brew_for_one_step_increase():
    state = new_game(seed=4, deck=(), potions=(GAMBLERS_BREW,),
                     relics=(THE_ABACUS,), enemy_attack=0)
    assert state.initial_die_roll == 3
    locked = step(step(state, SelectDieRoll(4)), LockDieRoll())
    assert locked.enemy_roll == 4
    assert locked.relic_uses == [1]
    assert locked.potions == [GAMBLERS_BREW]


def test_gamblers_brew_encoder_marks_die_choice():
    assert POTIONS[GAMBLERS_BREW.key] is GAMBLERS_BREW
    tokens = mechanic_tokens(GAMBLERS_BREW)
    assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.SELECT_DIE_ROLL)
    assert effect.resource == Resource.DIE_ROLL
    assert effect.amount == math.log1p(6)
