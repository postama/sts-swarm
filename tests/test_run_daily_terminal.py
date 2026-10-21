"""Board-game Terminal loses one HP after combat, before rewards."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, EffectType, EncounterRewardDefinition,
                           EnemyDefinition, Resource, RoomKind, RunMode,
                           Trigger, UsePotion, begin_combat, enter_room,
                           finish_combat, finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing, step)
from spire_rl.game.content.board_game.potions import FIRE_POTION
from spire_rl.game.daily_modifiers import TERMINAL


def _won_daily_combat(hp: int, *, terminal: bool):
    modifiers = frozenset({DailyModifier.TERMINAL}) if terminal else frozenset()
    run = new_run((), {}, player_hp=hp, run_mode=RunMode.DAILY,
                  daily_modifiers=modifiers, potions=(FIRE_POTION,))
    run = start_neow_daily_blessing(run)
    if not run.neow_daily_blessing_resolved:
        run = finish_neow_daily_blessing(run)
    combat = begin_combat(run, EnemyDefinition("terminal-test-enemy", 1, 0))
    won = step(combat, UsePotion(0))
    assert won.winner == "player"
    return run, won


def test_terminal_loses_one_hp_before_combat_rewards():
    run, won = _won_daily_combat(2, terminal=True)
    won.block = 5
    reward = EncounterRewardDefinition("terminal-test-reward", gold=3)
    finished = finish_combat(run, won, encounter_reward=reward)
    assert (finished.player_hp, finished.player_block) == (1, 5)
    assert finished.pending_gold_rewards == (3,)
    assert run.player_hp == 2
    ordinary, ordinary_win = _won_daily_combat(2, terminal=False)
    assert finish_combat(ordinary, ordinary_win).player_hp == 2


def test_terminal_lethal_loss_ends_run_without_rewards():
    run, won = _won_daily_combat(1, terminal=True)
    reward = EncounterRewardDefinition("terminal-test-reward", gold=3)
    finished = finish_combat(run, won, encounter_reward=reward)
    assert finished.player_hp == 0
    assert finished.pending_gold_rewards == ()
    with pytest.raises(ValueError, match="defeated player"):
        enter_room(finished, RoomKind.COMBAT)


def test_terminal_encodes_combat_end_timing_and_hp_loss():
    tokens = mechanic_tokens(TERMINAL)
    trigger = next(token for token in tokens
                   if token.trigger == Trigger.COMBAT_END)
    loss = next(token for token in tokens
                if token.effect_type == EffectType.LOSE_HP)
    assert tokens.index(trigger) < tokens.index(loss)
    assert loss.resource == Resource.PLAYER_HP
    assert loss.amount == math.log1p(1)
    assert SemanticEntityEncoder()(TERMINAL).shape == (64,)
