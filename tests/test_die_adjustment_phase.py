import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, LockDieRoll,
                           PotionDefinition, RelicDefinition, Resource,
                           SelectDieRoll, Target, Trigger, UseRelic,
                           legal_actions, new_game, step)


UP = RelicDefinition("test-up", (), active_effects=(
    Effect(EffectType.ADJUST_DIE_UP, 1, Target.SELF),
), active_uses_per_combat=1)
DOWN = RelicDefinition("test-down", (), active_effects=(
    Effect(EffectType.ADJUST_DIE_DOWN, 1, Target.SELF),
), active_uses_per_combat=1)
SELECTOR = PotionDefinition("test-selector", (
    Effect(EffectType.SELECT_DIE_ROLL, 6, Target.SELF),
))


def test_die_adjustments_wrap_toggle_and_charge_only_if_locked():
    up = new_game(seed=0, deck=(), relics=(UP,), enemy_attack=0)
    assert up.initial_die_roll == up.enemy_roll == 6
    selected = step(up, UseRelic(0))
    assert selected.enemy_roll == 1
    assert selected.relic_uses == [0]
    reverted = step(selected, UseRelic(0))
    assert reverted.enemy_roll == 6
    assert step(reverted, LockDieRoll()).relic_uses == [0]
    accepted = step(selected, LockDieRoll())
    assert accepted.relic_uses == [1]
    assert UseRelic(0) not in legal_actions(accepted)

    down = new_game(seed=3, deck=(), relics=(DOWN,), enemy_attack=0)
    assert down.initial_die_roll == down.enemy_roll == 1
    accepted_down = step(step(down, UseRelic(0)), LockDieRoll())
    assert accepted_down.enemy_roll == 6
    assert accepted_down.relic_uses == [1]


def test_die_adjustment_takes_priority_over_matching_potion_selection():
    state = new_game(seed=4, deck=(), relics=(UP,),
                     potions=(SELECTOR,), enemy_attack=0)
    assert state.initial_die_roll == 3
    plus_one = step(state, SelectDieRoll(4))
    locked_plus_one = step(plus_one, LockDieRoll())
    assert locked_plus_one.relic_uses == [1]
    assert locked_plus_one.potions == [SELECTOR]
    other = step(state, SelectDieRoll(5))
    locked_other = step(other, LockDieRoll())
    assert locked_other.relic_uses == [0]
    assert locked_other.potions == []


def test_up_and_down_adjustments_override_each_other_before_lock():
    state = new_game(seed=4, deck=(), relics=(UP, DOWN), enemy_attack=0)
    lowered = step(state, UseRelic(1))
    assert lowered.enemy_roll == 2
    raised = step(lowered, UseRelic(0))
    assert raised.enemy_roll == 4
    locked = step(raised, LockDieRoll())
    assert locked.relic_uses == [1, 0]


def test_die_adjustment_encoder_keeps_direction_and_numeric_step():
    for relic, effect_type in ((UP, EffectType.ADJUST_DIE_UP),
                               (DOWN, EffectType.ADJUST_DIE_DOWN)):
        tokens = mechanic_tokens(relic)
        assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
        effect = next(t for t in tokens if t.effect_type == effect_type)
        assert effect.resource == Resource.DIE_ROLL
        assert effect.amount == math.log1p(1)
    with pytest.raises(ValueError, match="one step"):
        Effect(EffectType.ADJUST_DIE_UP, 2, Target.SELF)
