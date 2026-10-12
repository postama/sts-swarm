from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, LockDieRoll,
                           PotionDefinition, SelectDieRoll, Target, Trigger,
                           new_game, step)
from spire_rl.game.definitions import EnemyMove


ENEMY = EnemyDefinition("intent_debuffer", 10, 0, moves=(
    EnemyMove("debuff_then_hit", (1, 2, 3), (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    ), intent_effects=(Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),)),
    EnemyMove("hit", (4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    )),
))
DIE_POTION = PotionDefinition("die_selector_fixture", (
    Effect(EffectType.SELECT_DIE_ROLL, 6, Target.SELF),
))


def test_intent_effect_waits_for_final_die_roll_and_applies_once():
    state = new_game(deck=(), enemy=ENEMY, potions=(DIE_POTION,))
    assert not state.die_roll_locked
    assert state.player_weak == 0
    state = step(state, SelectDieRoll(1))
    assert state.player_weak == 0
    state = step(state, LockDieRoll())
    assert state.player_weak == 1
    assert state.enemy_attack == 1


def test_intent_effect_is_encoded_at_die_lock():
    tokens = mechanic_tokens(ENEMY)
    assert any(token.kind == 4 and token.trigger == Trigger.DIE_LOCK
               for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.target == Target.PLAYER for token in tokens)
