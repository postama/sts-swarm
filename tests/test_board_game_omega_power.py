from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, Target, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.powers import OMEGA, POWERS
from spire_rl.game.definitions import DamageKind


def test_omega_power_deals_stack_scaled_thorns_damage_before_end_turn_cards():
    state = new_game(deck=(), enemy_hp=20, enemy_attack=0)
    state.player_power_definitions[OMEGA.key] = OMEGA
    state.power_stacks[OMEGA.key] = 5
    state.enemy_block = 2
    state.player_strength = 3
    state.enemy_vulnerable = 1
    finished = step(step(state, EndTurn()), ChooseEnemyTarget(0))
    assert (finished.enemy_block, finished.enemy_hp) == (0, 17)
    assert finished.power_stacks[OMEGA.key] == 5
    again = step(step(finished, EndTurn()), ChooseEnemyTarget(0))
    assert again.enemy_hp == 12


def test_omega_power_encodes_timing_target_damage_kind_and_stack_scaling():
    assert POWERS[OMEGA.key] is OMEGA
    tokens = mechanic_tokens(OMEGA)
    assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.damage_kind == DamageKind.THORNS for token in tokens)
    assert any(token.kind == 300 for token in tokens)
    assert any(token.kind == 25 for token in tokens)


def test_omega_power_damages_only_the_chosen_row():
    state = new_game(deck=(),
                     enemies=(EnemyDefinition("omega-front", 8, 0),
                              EnemyDefinition("omega-back", 8, 0)),
                     enemy_rows=(0, 1))
    state.player_power_definitions[OMEGA.key] = OMEGA
    state.power_stacks[OMEGA.key] = 3
    pending = step(state, EndTurn())
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0),
                                           ChooseEnemyTarget(1)}
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.enemy_hp, chosen.enemy_members[1].hp) == (8, 5)
