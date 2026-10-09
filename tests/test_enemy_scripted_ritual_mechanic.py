from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import (Effect, EffectType, EnemyDefinition, EnemyMove,
                                       ScriptedEnemyMove, Target, Trigger)


ENEMY = EnemyDefinition("scripted-test", 9, 0, prebattle_effects=(
    Effect(EffectType.GAIN_RITUAL, 1, Target.ENEMY),), scripted_moves=(
        ScriptedEnemyMove("opening", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
        )),
        ScriptedEnemyMove("repeat", (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
    ))


def test_scripted_moves_repeat_last_and_ritual_starts_after_first_enemy_turn():
    state = new_game(enemy=ENEMY)
    assert (state.enemy_move_index, state.enemy_attack, state.enemy_ritual) == (0, 1, 1)
    first = step(state, EndTurn())
    assert (first.player_hp, first.enemy_strength, first.enemy_turns_taken,
            first.enemy_move_index, first.enemy_attack) == (29, 1, 1, 1, 2)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_strength, second.enemy_turns_taken,
            second.enemy_move_index, second.enemy_attack) == (27, 2, 2, 1, 3)
    third = step(second, EndTurn())
    assert (third.player_hp, third.enemy_strength, third.enemy_turns_taken,
            third.enemy_move_index, third.enemy_attack) == (24, 3, 3, 1, 4)
    assert state.player_hp == 30


def test_scripted_turn_and_ritual_timing_are_encoded():
    tokens = mechanic_tokens(ENEMY)
    phases = [token.amount for token in tokens if token.kind == 22]
    assert len(phases) == 2 and phases[0] < phases[1]
    assert any(token.kind == 23 for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RITUAL
               and token.trigger == Trigger.ENEMY_TURN_END_AFTER_FIRST
               for token in tokens)


def test_scripted_opening_can_precede_die_moves():
    mixed = EnemyDefinition("mixed", 3, 0,
                            moves=(EnemyMove("die", (1, 2, 3, 4, 5, 6), ()),),
                            scripted_moves=(ScriptedEnemyMove("opening", ()),))
    assert any(token.kind == 35 for token in mechanic_tokens(mixed))
