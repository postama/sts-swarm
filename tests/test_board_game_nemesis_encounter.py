"""Nemesis elite encounter uses source ascension variants and relic reward."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, NEMESIS
from spire_rl.game.content.board_game.encounters.nemesis import make_nemesis_encounter


@pytest.mark.parametrize("ascension,key,hp,burns", (
    (0, "BGNemesis", 30, 4),
    (1, "BGNemesis_a1", 35, 5),
    (12, "BGNemesis_a12", 36, 5),
))
def test_nemesis_encounter_ascension_burns_and_elite_reward(
        ascension, key, hp, burns):
    encounter = make_nemesis_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is NEMESIS
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[0].effects[0].amount == burns
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (3,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
