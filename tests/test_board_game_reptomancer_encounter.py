"""Reptomancer elite encounter preserves ascension values and dagger summons."""

import pytest

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, REPTOMANCER
from spire_rl.game.content.board_game.encounters.reptomancer import make_reptomancer_encounter


@pytest.mark.parametrize("ascension,key,hp,first_attack", (
    (0, "BGReptomancer", 35, 3),
    (1, "BGReptomancer_a1", 40, 7),
    (12, "BGReptomancer_a12", 42, 7),
))
def test_reptomancer_encounter_summons_and_elite_reward(
        ascension, key, hp, first_attack):
    encounter = make_reptomancer_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is REPTOMANCER
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[1].effects[0].amount == first_attack
    combat = step(combat, EndTurn())
    assert [(member.definition.key, member.summon_slot)
            for member in combat.enemy_members[1:]] == [
                ("BGSnakeDagger", 0), ("BGSnakeDagger", 1)]
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (3,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
