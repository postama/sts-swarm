"""Collector boss summons two Torch Heads and has an A10 form."""

import pytest

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import COLLECTOR, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.collector import make_collector_encounter


@pytest.mark.parametrize("ascension,key,hp,rake", (
    (0, "BGTheCollector", 57, 5),
    (10, "BGTheCollector_a10", 60, 6),
))
def test_collector_encounter_summon_ascension_and_gold(ascension, key, hp, rake):
    encounter = make_collector_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is COLLECTOR
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[2].effects[0].amount == rake
    combat = step(combat, EndTurn())
    assert [member.summon_slot for member in combat.enemy_members[1:]] == [0, 1]
    assert all(member.definition.key == "BGTorchHead"
               for member in combat.enemy_members[1:])
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (3,)
