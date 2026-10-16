"""A lethal hit can queue one final enemy move without ending combat."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Resource, Target, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.definitions import EnemyMove, ScriptedEnemyMove


CHILD = EnemyDefinition("child", 2, 0, moves=(
    EnemyMove("attack", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),
))
SPLIT = ScriptedEnemyMove("split", (
    Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF, enemy=CHILD),
    Effect(EffectType.DEFEAT_SELF, 0, Target.ENEMY),
))
SPLITTER = EnemyDefinition("splitter", 3, 0, on_lethal_move=SPLIT)
STRIKE = CardDefinition("lethal_move_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))
SWEEP = CardDefinition("lethal_move_sweep", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES),
))


def test_lethal_hit_queues_split_and_defers_victory_until_children_die():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemy=SPLITTER,
                     player_hp=10)
    state.hand = [STRIKE.key]
    pending = step(state, PlayCard(0))
    assert not pending.terminal
    assert pending.enemy_hp == 0
    assert pending.enemy_pending_lethal_move
    assert pending.living_enemy_indices() == ()
    assert pending.combat_enemy_indices() == (0,)
    assert pending.enemy_override_move.key == "split"
    assert any(isinstance(action, EndTurn) for action in legal_actions(pending))
    spawned = step(pending, EndTurn())
    assert not spawned.terminal
    assert spawned.player_hp == 10
    assert spawned.living_enemy_indices() == (1,)
    assert len(spawned.enemy_members) == 2
    spawned.hand = [STRIKE.key]
    won = step(spawned, PlayCard(0, enemy_index=1))
    assert won.terminal and won.winner == "player"
    assert not state.terminal


def test_lethal_move_is_encoded_with_hp_trigger_and_summon_rules():
    tokens = mechanic_tokens(SPLITTER)
    assert any(token.kind == 169 and token.trigger == Trigger.LETHAL_HP_LOSS
               and token.resource == Resource.ENEMY_HP for token in tokens)
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == math.log1p(1) for token in tokens)
    with pytest.raises(ValueError, match="lethal move"):
        EnemyDefinition("invalid", 3, 0, on_lethal_move=ScriptedEnemyMove(
            "invalid", (Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),)))


def test_area_damage_cannot_cancel_queued_lethal_move():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE, SWEEP.key: SWEEP},
                     enemy=SPLITTER)
    state.hand = [STRIKE.key, SWEEP.key]
    pending = step(state, PlayCard(0))
    still_pending = step(pending, PlayCard(0))
    assert still_pending.enemy_pending_lethal_move
    assert not still_pending.enemy_death_triggered
    assert not still_pending.terminal
