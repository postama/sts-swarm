from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import Effect, EffectType, EnemyDefinition, EnemyMove, Target


ENEMY = EnemyDefinition("attack-then-vulnerable", 9, 0, moves=(EnemyMove(
    "hit_and_debuff", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
    )),))


def test_vulnerable_applied_after_hit_survives_until_next_enemy_attack():
    state = new_game(enemy=ENEMY)
    first = step(state, EndTurn())
    assert (first.player_hp, first.player_vulnerable) == (29, 1)
    second = step(first, EndTurn())
    assert (second.player_hp, second.player_vulnerable) == (27, 1)
    assert state.player_vulnerable == 0
