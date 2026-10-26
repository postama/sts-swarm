from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, EnemyDefinition, Target, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import WEAK_POTION


def test_weak_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(WEAK_POTION,))
    result = step(state, UsePotion(0))
    assert result.enemy_weak == 2
    assert result.potions == []


def test_weak_potion_applies_two_weak_only_to_chosen_enemy():
    state = new_game(deck=(), potions=(WEAK_POTION,), enemies=(
        EnemyDefinition("first", 5, 0), EnemyDefinition("second", 5, 0)))
    assert UsePotion(0, enemy_index=1) in legal_actions(state)
    after = step(state, UsePotion(0, enemy_index=1))
    assert (after.enemy_weak, after.enemy_members[1].weak) == (0, 2)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.target == Target.ENEMY
               for token in mechanic_tokens(WEAK_POTION))


def test_weak_potion_reduces_only_chosen_enemys_attack_and_spends_one_token():
    enemies = (EnemyDefinition("first", 5, 2),
               EnemyDefinition("second", 5, 2))
    state = new_game(deck=(), potions=(WEAK_POTION,), enemies=enemies)
    state.player_hp = 10

    weakened = step(state, UsePotion(0, enemy_index=1))
    after = step(weakened, EndTurn())
    assert after.player_hp == 7
    assert after.enemy_weak == 0
    assert after.enemy_members[1].weak == 1
