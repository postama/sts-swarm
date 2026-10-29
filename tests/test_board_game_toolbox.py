import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, LockDieRoll, Resource, Trigger,
                           UseRelic, new_game, step)
from spire_rl.game.content.board_game.relics import RELICS, THE_ABACUS, TOOLBOX
from spire_rl.game.definitions import EnemyDefinition, EnemyMove


def test_toolbox_wraps_one_to_six_and_spends_on_lock():
    state = new_game(seed=3, deck=(), relics=(TOOLBOX,), enemy_attack=0)
    assert state.initial_die_roll == state.enemy_roll == 1
    adjusted = step(state, UseRelic(0))
    assert adjusted.enemy_roll == 6
    locked = step(adjusted, LockDieRoll())
    assert locked.relic_uses == [1]


def test_toolbox_overrides_abacus_tentative_selection():
    state = new_game(seed=4, deck=(), relics=(THE_ABACUS, TOOLBOX),
                     enemy_attack=0)
    assert state.initial_die_roll == 3
    up = step(state, UseRelic(0))
    assert up.enemy_roll == 4
    down = step(up, UseRelic(1))
    assert down.enemy_roll == 2
    assert step(down, LockDieRoll()).relic_uses == [0, 1]


def test_toolbox_encoder_marks_negative_direction_and_one_step():
    assert RELICS[TOOLBOX.key] is TOOLBOX
    tokens = mechanic_tokens(TOOLBOX)
    assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.ADJUST_DIE_DOWN)
    assert effect.resource == Resource.DIE_ROLL
    assert effect.amount == math.log1p(1)


def test_toolbox_tentative_roll_updates_enemy_move_before_lock():
    enemy = EnemyDefinition("toolbox-intent", 10, 0, moves=(
        EnemyMove("low", (1, 2, 3), ()),
        EnemyMove("high", (4, 5, 6), ()),
    ))
    state = new_game(seed=3, deck=(), enemy=enemy, relics=(TOOLBOX,))
    assert (state.enemy_roll, state.enemy_move_index) == (1, 0)
    changed = step(state, UseRelic(0))
    assert (changed.enemy_roll, changed.enemy_move_index) == (6, 1)
    assert changed.relic_uses == [0]
    locked = step(changed, LockDieRoll())
    assert (locked.enemy_roll, locked.enemy_move_index) == (6, 1)
    assert locked.relic_uses == [1]
