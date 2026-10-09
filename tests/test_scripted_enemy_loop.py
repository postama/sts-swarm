import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.definitions import ScriptedEnemyMove


ENEMY = EnemyDefinition("loop-after-opening", hp=10, attack=0, scripted_moves=(
    ScriptedEnemyMove("opening", (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
    ScriptedEnemyMove("second", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
    ScriptedEnemyMove("third", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
), scripted_loop_start=1)


def test_scripted_enemy_repeats_selected_suffix_after_opening():
    state = new_game(deck=(), enemy=ENEMY)
    attacks = [state.enemy_attack]
    for _ in range(4):
        state = step(state, EndTurn())
        attacks.append(state.enemy_attack)
    assert attacks == [1, 2, 3, 2, 3]
    assert state.player_hp == 22


def test_scripted_loop_is_encoded_and_validated():
    tokens = mechanic_tokens(ENEMY)
    assert any(t.kind == 34 and t.amount > 0 for t in tokens)
    assert SemanticEntityEncoder()(ENEMY).shape == (64,)
    with pytest.raises(ValueError, match="scripted loop start"):
        EnemyDefinition("invalid", hp=10, attack=0, scripted_loop_start=0)
