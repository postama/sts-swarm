"""Gremlin Nob elite encounter selects the A12 opening and reward."""

import pytest

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, GREMLIN_NOB
from spire_rl.game.content.board_game.encounters.gremlin_nob import make_gremlin_nob_encounter
from spire_rl.game.content.board_game.powers import ANGER


@pytest.mark.parametrize("ascension,key,hp,opening_damage", (
    (0, "BGGremlinNob", 14, 0),
    (1, "BGGremlinNob_a1", 17, 0),
    (12, "BGGremlinNob_a12", 19, 1),
))
def test_gremlin_nob_encounter_ascension_opening_and_reward(
        ascension, key, hp, opening_damage):
    encounter = make_gremlin_nob_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is GREMLIN_NOB
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    combat = step(combat, EndTurn())
    assert combat.enemy_power_stacks[ANGER.key] == 1
    assert combat.player_hp == 30 - opening_damage
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
