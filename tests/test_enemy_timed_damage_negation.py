"""Enemy damage negation and turn-end expiry are shared power mechanics."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Resource, Target, new_game,
                           step)
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("timed-negation", (), max_stacks=1,
                        replace_stacks_on_apply=True,
                        negate_incoming_damage=True,
                        enemy_turn_ends_to_expire=2)
ATTACK = CardDefinition("attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def test_power_prevents_damage_without_spending_enemy_block_then_expires():
    state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [ATTACK.key, ATTACK.key]
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=POWER))
    protected = step(state, PlayCard(0))
    assert (protected.enemy_hp, protected.enemy_block) == (10, 2)
    assert protected.enemy_power_turn_ends_remaining == {POWER.key: 2}
    first_end = step(protected, EndTurn())
    assert first_end.enemy_power_turn_ends_remaining == {POWER.key: 1}
    assert POWER.key in first_end.enemy_power_stacks
    second_end = step(first_end, EndTurn())
    assert POWER.key not in second_end.enemy_power_stacks
    assert POWER.key not in second_end.enemy_power_definitions
    assert second_end.enemy_power_turn_ends_remaining == {}
    after = step(second_end, PlayCard(0))
    assert after.enemy_hp < 10


def test_reapplication_refreshes_enemy_power_duration():
    state = new_game(deck=(), enemy_attack=0)
    application = Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=POWER)
    _resolve(state, application)
    first_end = step(state, EndTurn())
    assert first_end.enemy_power_turn_ends_remaining[POWER.key] == 1
    _resolve(first_end, application)
    assert first_end.enemy_power_turn_ends_remaining[POWER.key] == 2
    assert first_end.enemy_power_stacks[POWER.key] == 1


def test_power_semantics_encode_damage_block_hp_and_duration():
    tokens = mechanic_tokens(POWER)
    assert {token.resource for token in tokens if token.kind == 142} == {
        Resource.ENEMY_BLOCK, Resource.ENEMY_HP}
    assert any(token.kind == 143 and token.resource == Resource.TURN_NUMBER
               and token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(POWER).shape == (16,)


def test_enemy_power_expiry_duration_must_be_positive():
    with pytest.raises(ValueError):
        PowerDefinition("bad", (), negate_incoming_damage=True,
                        enemy_turn_ends_to_expire=0)
