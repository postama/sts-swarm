"""A surviving enemy can reroll its die after taking normal HP damage."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, PlayCard, PowerDefinition, Resource,
                           Target, Trigger, TriggeredEffect, new_game, step)
from spire_rl.game.definitions import DamageKind, EnemyMove


REACTION = PowerDefinition("test-reactive", (), (
    TriggeredEffect(Trigger.ENEMY_NONLETHAL_NORMAL_HP_LOST, 1.0, (
        Effect(EffectType.REROLL_ENEMY_DIE, 0, Target.ENEMY),
    )),
))
ENEMY = EnemyDefinition("reactive-enemy", 10, 0,
                        moves=tuple(EnemyMove(f"move-{roll}", (roll,), (
                            Effect(EffectType.DEAL_DAMAGE, roll, Target.PLAYER),
                        )) for roll in range(1, 7)),
                        prebattle_effects=(
                            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                   power=REACTION),))
ATTACK = CardDefinition("reactive-test-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def _state():
    state = new_game(seed=17, deck=(), enemy=ENEMY,
                     cards={ATTACK.key: ATTACK})
    state.hand = [ATTACK.key]
    return state


def test_reactive_reroll_changes_locked_enemy_intent_deterministically():
    state = _state()
    expected_rng = state.rng.state
    expected = state.clone()
    expected_roll = int(expected.rng.random() * 6) + 1
    assert state.die_roll_locked
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 8
    assert after.enemy_roll == expected_roll
    assert after.enemy_move_index == expected_roll - 1
    assert after.enemy_attack == expected_roll
    assert after.rng.state == expected.rng.state
    assert state.rng.state == expected_rng


def test_reactive_reroll_requires_normal_nonlethal_hp_damage():
    blocked = _state()
    blocked.enemy_block = 2
    after_block = step(blocked, PlayCard(0))
    assert after_block.enemy_hp == 10
    assert after_block.rng.state == blocked.rng.state

    lethal = _state()
    lethal.enemy_hp = 2
    after_lethal = step(lethal, PlayCard(0))
    assert after_lethal.enemy_hp == 0
    assert after_lethal.rng.state == lethal.rng.state

    thorn = _state()
    before_thorn_rng = thorn.rng.state
    from spire_rl.game.engine import _resolve
    _resolve(thorn, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
                           damage_kind=DamageKind.THORNS))
    assert thorn.enemy_hp == 9
    assert thorn.rng.state == before_thorn_rng


def test_reactive_semantics_distinguish_forced_and_voluntary_rerolls():
    tokens = mechanic_tokens(REACTION)
    assert any(token.trigger == Trigger.ENEMY_NONLETHAL_NORMAL_HP_LOST
               for token in tokens)
    assert any(token.effect_type == EffectType.REROLL_ENEMY_DIE
               and token.resource == Resource.DIE_ROLL for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(REACTION).shape == (16,)


def test_forced_reroll_effect_validation():
    with pytest.raises(ValueError):
        Effect(EffectType.REROLL_ENEMY_DIE, 1, Target.ENEMY)
    with pytest.raises(ValueError):
        Effect(EffectType.REROLL_ENEMY_DIE, 0, Target.SELF)
