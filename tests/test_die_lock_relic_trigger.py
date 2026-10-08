from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                                       RelicDefinition, Target, Trigger, TriggeredEffect)


DIE_RELIC = RelicDefinition("die-three-block", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               min_enemy_roll=3, max_enemy_roll=3),
    )),
))
DIE_ENEMY = EnemyDefinition("die-enemy", 20, 0, moves=(
    EnemyMove("low", (1, 2), (Effect(EffectType.DEAL_DAMAGE, 0, Target.PLAYER),)),
    EnemyMove("middle", (3, 4), (Effect(EffectType.DEAL_DAMAGE, 0, Target.PLAYER),)),
    EnemyMove("high", (5, 6), (Effect(EffectType.DEAL_DAMAGE, 0, Target.PLAYER),)),
))


def test_die_relic_uses_locked_roll_even_with_fixed_attack_enemy():
    for seed in range(12):
        first = new_game(seed=seed, deck=(), relics=(DIE_RELIC,), enemy_attack=0)
        again = new_game(seed=seed, deck=(), relics=(DIE_RELIC,), enemy_attack=0)
        assert first.enemy_roll == again.enemy_roll
        assert first.enemy_roll in range(1, 7)
        assert first.block == (2 if first.enemy_roll == 3 else 0)
        next_turn = step(first, EndTurn())
        assert next_turn.block == (2 if next_turn.enemy_roll == 3 else 0)


def test_die_relic_and_enemy_move_share_the_same_roll():
    for seed in range(12):
        state = new_game(seed=seed, deck=(), relics=(DIE_RELIC,), enemy=DIE_ENEMY)
        assert state.enemy_move_index == (state.enemy_roll - 1) // 2
        assert state.block == (2 if state.enemy_roll == 3 else 0)


def test_die_lock_relic_encoder_marks_roll_and_timing():
    tokens = mechanic_tokens(DIE_RELIC)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.GAIN_BLOCK)
    assert effect.enemy_roll_condition == 1
    assert effect.min_enemy_roll == effect.max_enemy_roll
