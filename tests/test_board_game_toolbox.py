import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, LockDieRoll, Resource, Trigger,
                           UseRelic, new_game, step)
from spire_rl.game.content.board_game.relics import RELICS, THE_ABACUS, TOOLBOX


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
