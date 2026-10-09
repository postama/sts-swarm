import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.definitions import ScriptedEnemyMove


def _self_defeating_enemy() -> EnemyDefinition:
    return EnemyDefinition("self_defeating", hp=5, attack=0, scripted_moves=(
        ScriptedEnemyMove("last_attack", (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
        )),
    ))


def test_self_defeat_resolves_after_damage_and_ends_combat():
    enemy = _self_defeating_enemy()
    state = step(new_game(deck=(), enemy=enemy), EndTurn())
    assert (state.player_hp, state.enemy_hp, state.winner) == (28, 0, "player")
    assert any(token.effect_type == EffectType.DEFEAT_SELF
               and token.target == Target.ENEMY for token in mechanic_tokens(enemy))


def test_player_loses_if_attack_and_self_defeat_both_kill():
    state = step(new_game(deck=(), player_hp=2, enemy=_self_defeating_enemy()), EndTurn())
    assert (state.player_hp, state.enemy_hp, state.winner) == (0, 0, "enemy")


@pytest.mark.parametrize("amount,target", [(1, Target.ENEMY), (0, Target.SELF)])
def test_self_defeat_requires_enemy_target_and_zero_amount(amount, target):
    with pytest.raises(ValueError, match="enemy self-defeat"):
        Effect(EffectType.DEFEAT_SELF, amount, target)
