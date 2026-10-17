"""Lagavulin elite encounter selects source opening by ascension."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, LAGAVULIN
from spire_rl.game.content.board_game.encounters.lagavulin import make_lagavulin_encounter


@pytest.mark.parametrize("ascension,key,hp,opening", (
    (0, "BGLagavulin", 22, "sleep"),
    (1, "BGLagavulin_a1", 22, "siphon_soul"),
    (12, "BGLagavulin_a12", 24, "siphon_soul"),
))
def test_lagavulin_encounter_ascension_and_elite_reward(
        ascension, key, hp, opening):
    encounter = make_lagavulin_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is LAGAVULIN
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[0].key == opening
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
