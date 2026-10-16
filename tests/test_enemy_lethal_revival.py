"""A lethal hit can queue a rebirth turn and then enter a new scripted phase."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Resource, Target, Trigger, new_game, step
from spire_rl.game.definitions import PowerDefinition, ScriptedEnemyMove
from spire_rl.game.engine import _resolve


MARKER = PowerDefinition("unawakened", (), marks_first_defeat_revival=True)
REBIRTH = ScriptedEnemyMove("rebirth", (
    Effect(EffectType.HEAL, 5, Target.ENEMY),
    Effect(EffectType.GAIN_STRENGTH, 2, Target.ENEMY),
), next_move_index=1)
ENEMY = EnemyDefinition("reviving-enemy", 5, 0,
                        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                  Target.ENEMY, power=MARKER),),
                        scripted_moves=(
                            ScriptedEnemyMove("first", (Effect(
                                EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
                            ScriptedEnemyMove("second", (Effect(
                                EffectType.DEAL_DAMAGE, 2, Target.PLAYER),),
                                              next_move_index=1),
                        ), on_lethal_move=REBIRTH,
                        on_lethal_effects=(Effect(
                            EffectType.CLEAR_ALL_ENEMY_POWERS, 0, Target.ENEMY),))


def test_lethal_hit_clears_powers_then_rebirths_on_enemy_turn():
    state = new_game(deck=(), enemy=ENEMY, player_hp=20)
    state.enemy_strength = 3
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert state.enemy_hp == 0
    assert state.enemy_pending_lethal_move
    assert state.enemy_strength == 0
    assert not state.enemy_power_stacks
    assert state.enemy_override_move is REBIRTH
    clone = state.clone()
    assert clone.enemy_pending_lethal_move
    state = step(state, EndTurn())
    assert not state.enemy_pending_lethal_move
    assert (state.enemy_hp, state.enemy_strength) == (5, 2)
    assert (state.enemy_move_index, state.enemy_attack) == (1, 4)
    assert state.player_hp == 20
    state = step(state, EndTurn())
    assert state.player_hp == 16
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert (state.enemy_hp, state.winner) == (0, "player")


def test_rebirth_is_encoded_as_deferred_move_with_transition():
    tokens = mechanic_tokens(ENEMY)
    assert any(token.kind == 169 and token.trigger == Trigger.LETHAL_HP_LOSS
               and token.resource == Resource.ENEMY_HP for token in tokens)
    assert any(token.kind == 180 and token.trigger == Trigger.ENEMY_TURN
               for token in tokens)
    assert any(token.kind == 175 and token.amount == math.log1p(2)
               and token.trigger == Trigger.ENEMY_TURN for token in tokens)
    assert any(token.effect_type == EffectType.CLEAR_ALL_ENEMY_POWERS
               for token in tokens)


def test_rebirth_requires_healing_and_scripted_destination():
    with pytest.raises(ValueError, match="lethal move"):
        EnemyDefinition("bad", 5, 0, on_lethal_move=ScriptedEnemyMove(
            "heal", (Effect(EffectType.HEAL, 5, Target.ENEMY),)))
    with pytest.raises(ValueError, match="lethal effects"):
        EnemyDefinition("bad", 5, 0, on_lethal_effects=(Effect(
            EffectType.CLEAR_ALL_ENEMY_POWERS, 0, Target.ENEMY),))
