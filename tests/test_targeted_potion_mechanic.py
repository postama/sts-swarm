"""Targeted potions choose an enemy and keep damage categories in model inputs."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, IllegalAction,
                           PotionDefinition, Target, UsePotion, legal_actions,
                           new_game, step)
from spire_rl.game.definitions import DamageKind


THROWN = PotionDefinition("test-thrown", (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           damage_kind=DamageKind.THORNS),))
ENEMIES = (EnemyDefinition("first", 5, 0), EnemyDefinition("second", 5, 0))


def test_targeted_potion_offers_each_living_enemy_and_damages_only_choice():
    state = new_game(deck=(), potions=(THROWN,), enemies=ENEMIES)
    assert {action for action in legal_actions(state)
            if isinstance(action, UsePotion)} == {
                UsePotion(0, enemy_index=0), UsePotion(0, enemy_index=1)}

    after = step(state, UsePotion(0, enemy_index=1))
    assert (after.enemy_hp, after.enemy_members[1].hp) == (5, 3)
    assert (state.enemy_hp, state.enemy_members[1].hp) == (5, 5)
    assert after.potions == []
    with pytest.raises(IllegalAction):
        step(state, UsePotion(0, enemy_index=2))


def test_targeted_potion_excludes_defeated_enemy_and_encodes_damage_kind():
    state = new_game(deck=(), potions=(THROWN,), enemies=ENEMIES)
    state.enemy_hp = 0
    actions = {action for action in legal_actions(state)
               if isinstance(action, UsePotion)}
    assert actions == {UsePotion(0, enemy_index=1)}
    tokens = mechanic_tokens(THROWN)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY
               and token.damage_kind == DamageKind.THORNS for token in tokens)
