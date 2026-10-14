"""An enemy can replace its first visible intent after losing HP."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, EnemyDefinition,
                           PlayCard, Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.definitions import ScriptedEnemyMove

ENEMY = EnemyDefinition("test-wake-on-hit", 5, 0, scripted_moves=(
    ScriptedEnemyMove("sleep", ()),
    ScriptedEnemyMove("attack", (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
), scripted_loop_start=1,
    on_first_hp_loss_move=ScriptedEnemyMove("stunned", ()))


def test_first_hp_loss_replaces_sleep_intent_then_attack_resumes() -> None:
    state = new_game(deck=(STRIKE_RED.key,), cards={STRIKE_RED.key: STRIKE_RED},
                     hand_size=1, enemy=ENEMY)
    assert state.enemy_override_move is None
    hit = step(state, PlayCard(0))
    assert hit.enemy_hp == 4
    assert hit.enemy_override_move.key == "stunned"
    assert hit.enemy_attack == 0
    assert state.enemy_override_move is None
    after_stun = step(hit, EndTurn())
    assert after_stun.player_hp == state.player_hp
    assert after_stun.enemy_override_move is None
    assert after_stun.enemy_attack == 2
    after_attack = step(after_stun, EndTurn())
    assert after_attack.player_hp == state.player_hp - 2


def test_unhit_enemy_keeps_sleep_intent_and_same_following_attack() -> None:
    state = new_game(deck=(), enemy=ENEMY)
    after_sleep = step(state, EndTurn())
    assert after_sleep.enemy_override_move is None
    assert after_sleep.player_hp == state.player_hp
    assert after_sleep.enemy_attack == 2


def test_poison_hp_loss_also_triggers_the_first_move_reaction() -> None:
    poison = CardDefinition("test-poison", 0, (
        Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),
    ))
    state = new_game(deck=(poison.key,), cards={poison.key: poison},
                     hand_size=1, enemy=ENEMY)
    applied = step(state, PlayCard(0))
    assert applied.enemy_override_move is None
    after_stun = step(applied, EndTurn())
    assert after_stun.enemy_hp == 4
    assert after_stun.player_hp == state.player_hp
    assert after_stun.enemy_attack == 2


def test_hp_loss_reaction_requires_script_and_encodes_phase_trigger() -> None:
    assert any(token.kind == 161 and token.trigger == Trigger.ENEMY_HP_LOST
               and token.resource == Resource.ENEMY_PHASE
               for token in mechanic_tokens(ENEMY))
    with pytest.raises(ValueError, match="requires scripted"):
        EnemyDefinition("invalid", 5, 0,
                        on_first_hp_loss_move=ScriptedEnemyMove("stunned", ()))
