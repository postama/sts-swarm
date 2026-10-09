import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step


def test_enemy_barricade_keeps_block_and_clones_independently():
    barricade_enemy = EnemyDefinition("armored", hp=6, attack=0, prebattle_effects=(
        Effect(EffectType.GAIN_BARRICADE, 0, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 4, Target.ENEMY),
    ))
    initial = new_game(deck=(), enemy=barricade_enemy)
    assert (initial.enemy_barricade, initial.enemy_block) == (True, 4)
    after = step(initial, EndTurn())
    assert (after.enemy_block, initial.enemy_block) == (4, 4)
    assert any(token.effect_type == EffectType.GAIN_BARRICADE
               and token.target == Target.ENEMY for token in mechanic_tokens(barricade_enemy))


def test_enemy_without_barricade_loses_block_on_turn():
    enemy = EnemyDefinition("unarmored", hp=6, attack=0, prebattle_effects=(
        Effect(EffectType.GAIN_BLOCK, 4, Target.ENEMY),
    ))
    assert step(new_game(deck=(), enemy=enemy), EndTurn()).enemy_block == 0


@pytest.mark.parametrize("amount,target", [(1, Target.ENEMY), (0, Target.PLAYER)])
def test_barricade_effect_has_valid_amount_and_target(amount, target):
    with pytest.raises(ValueError, match="Barricade"):
        Effect(EffectType.GAIN_BARRICADE, amount, target)
