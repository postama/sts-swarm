"""Hexaghost boss selects A10 HP and Burn counts under the source reward."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, HEXAGHOST
from spire_rl.game.content.board_game.encounters.hexaghost import make_hexaghost_encounter


@pytest.mark.parametrize("ascension,key,hp,opening_burns", (
    (0, "BGHexaghost", 36, 1),
    (10, "BGHexaghost_a10", 38, 2),
))
def test_hexaghost_encounter_ascension_burns_and_gold(
        ascension, key, hp, opening_burns):
    encounter = make_hexaghost_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is HEXAGHOST
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[0].effects[1].amount == opening_burns
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (3,)
