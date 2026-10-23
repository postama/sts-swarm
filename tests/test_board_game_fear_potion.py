from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, Target, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import FEAR_POTION


def test_fear_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(FEAR_POTION,))
    result = step(state, UsePotion(0))
    assert result.enemy_vulnerable == 1
    assert result.potions == []


def test_fear_potion_applies_vulnerable_only_to_chosen_enemy():
    state = new_game(deck=(), potions=(FEAR_POTION,), enemies=(
        EnemyDefinition("first", 5, 0), EnemyDefinition("second", 5, 0)))
    assert UsePotion(0, enemy_index=1) in legal_actions(state)
    after = step(state, UsePotion(0, enemy_index=1))
    assert (after.enemy_vulnerable, after.enemy_members[1].vulnerable) == (0, 1)
    assert any(token.effect_type == EffectType.APPLY_VULNERABLE
               and token.target == Target.ENEMY
               for token in mechanic_tokens(FEAR_POTION))
