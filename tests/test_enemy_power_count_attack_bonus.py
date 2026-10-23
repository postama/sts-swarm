"""Enemy attacks can scale with Power cards currently in play."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, PowerDefinition, Resource,
                           Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


SCALER = PowerDefinition("test-power-count-scaler", (),
                         enemy_attack_bonus_per_player_power_in_play=2)
EXPIRES = PowerDefinition("test-expiring-power", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 0, Target.SELF),
    )),
), expires_after_end_turn=True)
POWER_CARD = CardDefinition("test-expiring-power-card", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=EXPIRES),
), power=True)
ENEMY = EnemyDefinition("test-power-count-enemy", 10, 0,
                        prebattle_effects=(
                            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                   power=SCALER),
                        ), scripted_moves=(ScriptedEnemyMove("strike", (
                            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                        ), next_move_index=0),))


def test_attack_bonus_tracks_powers_in_play_and_expires_before_enemy_attack():
    state = new_game(deck=(), cards={POWER_CARD.key: POWER_CARD},
                     enemy=ENEMY, enemy_attack=0)
    state.hand = [POWER_CARD.key]
    assert state.enemy_attack == 1
    powered = step(state, PlayCard(0))
    assert powered.enemy_attack == 3
    assert powered.enemy_strength == 0
    assert powered.active_powers == [POWER_CARD.key]
    ended = step(powered, EndTurn())
    assert ended.active_powers == []
    assert ended.player_hp == state.player_hp - 1
    assert ended.enemy_attack == 1


def test_power_count_bonus_is_typed_and_nonnegative():
    token = next(token for token in mechanic_tokens(SCALER) if token.kind == 295)
    assert token.effect_type == EffectType.DEAL_DAMAGE
    assert token.target == Target.PLAYER
    assert token.resource == Resource.PLAYER_POWERS_IN_PLAY
    assert token.amount == math.log1p(2)
    with pytest.raises(ValueError, match="Power-card attack bonus"):
        PowerDefinition("invalid", (),
                        enemy_attack_bonus_per_player_power_in_play=-1)
