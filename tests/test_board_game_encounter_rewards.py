"""Pinned encounter reward rows resolve through run reward queues."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EnemyDefinition, EffectType, RoomKind,
                           begin_combat, enter_room, finish_combat, new_run)
from spire_rl.game.content.board_game.encounter_rewards import ENCOUNTER_REWARDS
from spire_rl.game.content.board_game.potions import BLOCK_POTION, FIRE_POTION
from spire_rl.game.content.board_game.relics import WHITE_BEAST


def _finish(run, key, *, ascension=0):
    combat = begin_combat(run, EnemyDefinition("reward_test_enemy", 1, 0))
    combat.enemy_hp = 0
    return finish_combat(run, combat,
                         encounter_reward=ENCOUNTER_REWARDS[key],
                         ascension=ascension)


def test_source_table_has_64_distinct_encounters_and_spire_rewards():
    assert len(ENCOUNTER_REWARDS) == 64
    reward = ENCOUNTER_REWARDS["BoardGame:Shield and Spear"]
    assert (reward.gold, reward.potion, reward.relic, reward.upgrade) == (
        0, False, True, False)
    run = enter_room(new_run((), {}, player_hp=10,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    finished = _finish(run, reward.key)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_potion_rewards == ()
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               for token in mechanic_tokens(reward))


def test_easy_jaw_worm_reward_and_white_beast_extra_potion():
    key = "BoardGame:Jaw Worm (Easy)"
    assert ENCOUNTER_REWARDS[key].gold == 1
    run = enter_room(new_run((), {}, player_hp=10, relics=(WHITE_BEAST,),
                             potion_deck=(BLOCK_POTION.key, FIRE_POTION.key)),
                     RoomKind.COMBAT)
    finished = _finish(run, key)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION, FIRE_POTION)


def test_boss_gold_reduction_uses_room_and_ascension():
    run = enter_room(new_run((), {}, player_hp=10), RoomKind.BOSS)
    assert _finish(run, "The Guardian", ascension=0).pending_gold_rewards == (3,)
    assert _finish(run, "The Guardian", ascension=10).pending_gold_rewards == (2,)
    assert _finish(run, "Time Eater", ascension=10).pending_gold_rewards == ()


def test_run_combat_uses_matching_enemy_reward_without_manual_lookup():
    run = enter_room(new_run((), {}, player_hp=10), RoomKind.COMBAT)
    combat = begin_combat(run, EnemyDefinition("BGCultist", 1, 0))
    assert combat.clone().encounter_reward_key == "BGCultist"
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)


def test_group_encounter_key_selects_its_reward_row():
    run = enter_room(new_run((), {}, player_hp=10,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    enemies = (EnemyDefinition("first member", 1, 0),
               EnemyDefinition("second member", 1, 0))
    with pytest.raises(ValueError, match="unknown encounter reward key"):
        begin_combat(run, enemies, encounter_key="missing group")
    combat = begin_combat(run, enemies, enemy_rows=(0, 1),
                          encounter_key="BoardGame:Easy Small Slimes")
    assert len(combat.enemy_members) == 2
    assert combat.encounter_reward_key == "BoardGame:Easy Small Slimes"
    assert [member.row for member in combat.enemy_members] == [0, 1]
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
