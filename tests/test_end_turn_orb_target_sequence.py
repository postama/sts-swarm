from spire_rl.game import (ChooseEnemyTarget, Effect, EffectType, EndTurn,
                           EnemyDefinition, OrbDefinition, Target,
                           legal_actions, new_game, step)


CHOSEN_PASSIVE = OrbDefinition("chosen-passive", passive_effects=(
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY),
), evoke_effects=())


def test_end_turn_resolves_each_orb_target_before_next_passive_and_poison():
    enemies = (EnemyDefinition("first", 2, 0), EnemyDefinition("second", 4, 0))
    state = new_game(deck=(), enemies=enemies, orb_slots=2)
    state.orbs = [CHOSEN_PASSIVE, CHOSEN_PASSIVE]
    state.enemy_members[1].poison = 1

    pending = step(state, EndTurn())
    assert [enemy.hp for enemy in pending.enemy_members] == [2, 4]
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))

    first = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in first.enemy_members] == [1, 4]
    assert legal_actions(first) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))

    second = step(first, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in second.enemy_members] == [1, 2]
    assert second.turn == pending.turn + 1
