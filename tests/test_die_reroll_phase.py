import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, IllegalAction,
                           LockDieRoll, RelicDefinition, Resource, Target,
                           Trigger, TriggeredEffect, UseRelic, legal_actions,
                           new_game, step)


REROLLER = RelicDefinition("test-reroller", (), active_effects=(
    Effect(EffectType.REROLL_DIE, 0, Target.SELF),
), active_uses_per_combat=1)
BLOCK_ON_THREE = RelicDefinition("test-block-on-three", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               min_enemy_roll=3, max_enemy_roll=3),
    )),
))


def test_die_roll_remains_pending_until_locked_or_rerolled():
    state = new_game(seed=4, deck=(), enemy_attack=0,
                     relics=(REROLLER, BLOCK_ON_THREE))
    assert state.enemy_roll == 3
    assert state.block == 0
    assert not state.die_roll_locked
    assert legal_actions(state) == (UseRelic(0), LockDieRoll())
    with pytest.raises(IllegalAction):
        step(state, EndTurn())
    accepted = step(state, LockDieRoll())
    assert accepted.die_roll_locked
    assert accepted.block == 2
    assert UseRelic(0) not in legal_actions(accepted)
    assert not step(accepted, EndTurn()).die_roll_locked


def test_reroll_changes_roll_before_die_relics_fire_and_is_once_per_combat():
    state = new_game(seed=4, deck=(), enemy_attack=0,
                     relics=(REROLLER, BLOCK_ON_THREE))
    changed = step(state, UseRelic(0))
    assert (state.enemy_roll, changed.enemy_roll) == (3, 6)
    assert changed.rng.state != state.rng.state
    assert changed.enemy_roll in range(1, 7)
    assert changed.block == 0
    assert changed.relic_uses == [1, 0]
    assert legal_actions(changed) == (LockDieRoll(),)
    locked = step(changed, LockDieRoll())
    assert locked.block == (2 if locked.enemy_roll == 3 else 0)
    next_turn = step(locked, EndTurn())
    assert next_turn.die_roll_locked
    assert UseRelic(0) not in legal_actions(next_turn)


def test_die_reroll_definition_encodes_phase_and_roll_resource():
    tokens = mechanic_tokens(REROLLER)
    assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.REROLL_DIE)
    assert effect.resource == Resource.DIE_ROLL
    with pytest.raises(ValueError, match="zero amount"):
        Effect(EffectType.REROLL_DIE, 1, Target.SELF)
    with pytest.raises(ValueError, match="self target"):
        Effect(EffectType.REROLL_DIE, 0, Target.ENEMY)
