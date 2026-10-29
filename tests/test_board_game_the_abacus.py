import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, LockDieRoll, Resource,
                           Trigger, UseRelic, legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import RELICS, THE_ABACUS
from spire_rl.game.definitions import EnemyDefinition, EnemyMove


def test_the_abacus_wraps_six_to_one_and_spends_only_when_locked():
    state = new_game(seed=0, deck=(), relics=(THE_ABACUS,), enemy_attack=0)
    assert state.initial_die_roll == state.enemy_roll == 6
    assert legal_actions(state) == (UseRelic(0), LockDieRoll())
    changed = step(state, UseRelic(0))
    assert changed.enemy_roll == 1
    assert changed.relic_uses == [0]
    reverted = step(changed, UseRelic(0))
    assert reverted.enemy_roll == 6
    assert step(reverted, LockDieRoll()).relic_uses == [0]
    accepted = step(changed, LockDieRoll())
    assert accepted.relic_uses == [1]
    assert UseRelic(0) not in legal_actions(accepted)
    assert step(accepted, EndTurn()).die_roll_locked


def test_the_abacus_encoder_marks_die_step_and_one_use():
    assert RELICS[THE_ABACUS.key] is THE_ABACUS
    tokens = mechanic_tokens(THE_ABACUS)
    assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
    assert any(t.kind == 29 for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.ADJUST_DIE_UP)
    assert effect.resource == Resource.DIE_ROLL
    assert effect.amount == math.log1p(1)


def test_the_abacus_tentative_roll_updates_enemy_move_before_lock():
    enemy = EnemyDefinition("abacus-intent", 10, 0, moves=(
        EnemyMove("low", (1, 2, 3), ()),
        EnemyMove("high", (4, 5, 6), ()),
    ))
    state = new_game(seed=0, deck=(), enemy=enemy, relics=(THE_ABACUS,))
    assert (state.enemy_roll, state.enemy_move_index) == (6, 1)
    changed = step(state, UseRelic(0))
    assert (changed.enemy_roll, changed.enemy_move_index) == (1, 0)
    assert changed.relic_uses == [0]
    locked = step(changed, LockDieRoll())
    assert (locked.enemy_roll, locked.enemy_move_index) == (1, 0)
    assert locked.relic_uses == [1]
