"""Pinned source: powers/BGVulnerableWatchPlayerPower.java."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, VULNERABLE_WATCH_PLAYER
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _resolve


ATTACKER = EnemyDefinition("watch_attacker", 5, 0, moves=(
    EnemyMove("attack", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),
))
IDLER = EnemyDefinition("watch_idler", 5, 0, moves=(
    EnemyMove("idle", (1, 2, 3, 4, 5, 6), ()),
))


def test_watcher_removes_one_vulnerable_before_attack_then_expires():
    state = new_game(deck=(), enemy=ATTACKER, player_hp=10)
    state.player_vulnerable = 1
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=VULNERABLE_WATCH_PLAYER))
    after = step(state, EndTurn())
    assert (after.player_hp, after.player_vulnerable) == (9, 0)
    assert VULNERABLE_WATCH_PLAYER.key not in after.enemy_power_stacks
    assert step(after, EndTurn()).player_hp == 8


def test_watcher_does_not_remove_vulnerable_for_idle_intent():
    state = new_game(deck=(), enemy=IDLER)
    state.player_vulnerable = 2
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=VULNERABLE_WATCH_PLAYER))
    after = step(state, EndTurn())
    assert after.player_vulnerable == 2
    assert VULNERABLE_WATCH_PLAYER.key not in after.enemy_power_stacks


def test_watcher_is_registered_and_encodes_timing_condition_and_quantity():
    assert POWERS[VULNERABLE_WATCH_PLAYER.key] is VULNERABLE_WATCH_PLAYER
    tokens = mechanic_tokens(VULNERABLE_WATCH_PLAYER)
    assert any(token.trigger == Trigger.ENEMY_TURN for token in tokens)
    assert any(token.effect_type == EffectType.REDUCE_VULNERABLE
               and token.amount == math.log1p(1)
               and token.resource == Resource.PLAYER_VULNERABLE for token in tokens)
    assert any(token.kind == 171 and token.resource == Resource.ENEMIES_ATTACKING
               for token in tokens)
