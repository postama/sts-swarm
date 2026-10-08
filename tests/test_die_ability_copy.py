import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, DeclineDieCopy, Effect, EffectType,
                           EndTurn, IllegalAction, PowerDefinition, Resource,
                           RelicDefinition, Target, Trigger, TriggeredEffect,
                           legal_actions, new_game, step)


COPY_POWER = PowerDefinition("test-any-die-copy", (
    Effect(EffectType.GRANT_DIE_COPY_ANY, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.DIE_COPY_USED, 1.0, (
        Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF),
    )),
    TriggeredEffect(Trigger.DIE_COPY_DECLINED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF),
    )),
), max_stacks=1)
GRANTER = RelicDefinition("test-die-granter", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=COPY_POWER,
               min_enemy_roll=6, max_enemy_roll=6),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
BLOCKER = RelicDefinition("test-die-blocker", (), die_ability_effects=(
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
))


def test_copy_die_ability_is_a_required_one_use_choice():
    state = new_game(seed=0, deck=(), relics=(GRANTER, BLOCKER), enemy_attack=0)
    assert state.enemy_roll == 6
    assert state.die_copy_any == 1
    assert state.power_stacks[COPY_POWER.key] == 1
    assert legal_actions(state) == (CopyDieAbility(0), CopyDieAbility(1),
                                    DeclineDieCopy())
    with pytest.raises(IllegalAction):
        step(state, EndTurn())
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 3
    assert copied.die_copy_any == 0
    assert COPY_POWER.key not in copied.power_stacks
    assert EndTurn() in legal_actions(copied)
    assert state.block == 0


def test_declining_die_copy_resolves_power_fallback():
    state = new_game(seed=0, deck=(), relics=(GRANTER, BLOCKER), enemy_attack=0)
    declined = step(state, DeclineDieCopy())
    assert declined.block == 1
    assert declined.die_copy_any == 0
    assert COPY_POWER.key not in declined.power_stacks


def test_die_copy_encoder_marks_grant_clear_and_copyable_ability():
    tokens = mechanic_tokens(GRANTER)
    assert any(t.trigger == Trigger.DIE_ABILITY for t in tokens)
    assert any(t.effect_type == EffectType.GRANT_DIE_COPY_ANY
               and t.resource == Resource.DIE_ABILITY for t in tokens)
    power_tokens = mechanic_tokens(COPY_POWER)
    assert any(t.trigger == Trigger.DIE_COPY_DECLINED for t in power_tokens)
    assert any(t.effect_type == EffectType.CLEAR_DIE_COPY_ANY
               for t in power_tokens)
    with pytest.raises(ValueError, match="one self-targeted"):
        Effect(EffectType.GRANT_DIE_COPY_ANY, 2, Target.SELF)
    with pytest.raises(ValueError, match="zero amount"):
        Effect(EffectType.CLEAR_DIE_COPY_ANY, 1, Target.SELF)
