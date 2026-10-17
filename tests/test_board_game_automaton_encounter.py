"""Automaton boss opens with a pooled Orb and has an A10 form."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import AUTOMATON, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.automaton import make_automaton_encounter


@pytest.mark.parametrize("ascension,key,hp,beam", (
    (0, "BGBronzeAutomaton", 55, 7),
    (10, "BGBronzeAutomaton_a10", 60, 9),
))
def test_automaton_encounter_orb_ascension_and_gold(ascension, key, hp, beam):
    encounter = make_automaton_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is AUTOMATON
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter, seed=3)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[3].effects[0].amount == beam
    assert len(combat.enemy_members) == 2
    assert combat.enemy_members[1].definition.key.startswith("BGBronzeOrb_")
    assert combat.enemy_members[1].summoner_index == 0
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (3,)
