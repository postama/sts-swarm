"""Taskmaster elite trio keeps the default Blue Slaver and ascended boss."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, TASKMASTER
from spire_rl.game.content.board_game.encounters.taskmaster import make_taskmaster_encounter


@pytest.mark.parametrize("ascension,key,hp", (
    (0, "BGSlaverBoss", 13),
    (1, "BGSlaverBoss_a1", 13),
    (2, "BGSlaverBoss_a2", 15),
    (12, "BGSlaverBoss_a12", 16),
))
def test_taskmaster_encounter_members_and_elite_reward(ascension, key, hp):
    encounter = make_taskmaster_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is TASKMASTER
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGBlueSlaver_W2d", key, "BGRedSlaver"]
    assert combat.enemy_members[1].hp == hp
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
