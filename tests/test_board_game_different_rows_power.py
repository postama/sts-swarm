"""The source's marker keeps row geometry visible to the model."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Resource, Target, new_game
from spire_rl.game.content.board_game.powers import DIFFERENT_ROWS


def test_different_rows_power_preserves_encounter_positions_and_encoding():
    front = EnemyDefinition("front_fixture", 8, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=DIFFERENT_ROWS),))
    rear = EnemyDefinition("rear_fixture", 8, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=DIFFERENT_ROWS),))
    state = new_game(deck=(), enemies=(front, rear), enemy_rows=(0, 1))
    assert [member.row for member in state.enemy_members] == [0, 1]
    assert all(member.power_stacks[DIFFERENT_ROWS.key] == 1
               for member in state.enemy_members)
    assert any(token.kind == 181 and token.resource == Resource.ENEMY_ROW
               for token in mechanic_tokens(DIFFERENT_ROWS))
