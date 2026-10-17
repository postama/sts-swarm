"""Gremlin Leader replaces source placeholders with two persistent slots."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, GREMLIN_LEADER
from spire_rl.game.content.board_game.encounters.gremlin_leader import make_gremlin_leader_encounter


@pytest.mark.parametrize("ascension,key,hp", (
    (0, "BGGremlinLeader", 30),
    (1, "BGGremlinLeader_a1", 35),
    (12, "BGGremlinLeader_a12", 40),
))
def test_gremlin_leader_encounter_slots_and_elite_reward(ascension, key, hp):
    encounter = make_gremlin_leader_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is GREMLIN_LEADER
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter, seed=4)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert [member.summon_slot for member in combat.enemy_members[1:]] == [0, 1]
    assert all(member.summoner_index == 0 for member in combat.enemy_members[1:])
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
