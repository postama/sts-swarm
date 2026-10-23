from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, Target,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.content.board_game.potions import FIRE_POTION
from spire_rl.game.content.board_game.powers import FLIGHT


def test_fire_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(FIRE_POTION,))
    result = step(state, UsePotion(0))
    assert result.enemy_hp == 26
    assert result.potions == []


def test_fire_potion_targets_one_enemy_and_bypasses_flight_normal_damage_cap():
    flying = EnemyDefinition("flying", 6, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=FLIGHT),))
    state = new_game(deck=(), potions=(FIRE_POTION,), enemies=(
        EnemyDefinition("plain", 6, 0), flying))
    assert UsePotion(0, enemy_index=1) in legal_actions(state)
    after = step(state, UsePotion(0, enemy_index=1))
    assert (after.enemy_hp, after.enemy_members[1].hp) == (6, 2)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY
               and token.damage_kind == DamageKind.THORNS
               for token in mechanic_tokens(FIRE_POTION))
