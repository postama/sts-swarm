"""Maw's registered encounter selects the source ascension move variant."""

import pytest

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, MAW
from spire_rl.game.content.board_game.encounters.maw import make_maw_encounter


@pytest.mark.parametrize("ascension,enemy_key,roar_hp,slam_amount", (
    (0, "BGMaw", 30, 6),
    (7, "BGMaw_a7", 28, 8),
))
def test_maw_encounter_ascension_and_gold(ascension, enemy_key, roar_hp, slam_amount):
    encounter = make_maw_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is MAW
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert combat.enemy_definition.key == enemy_key
    assert combat.enemy_hp == 28
    assert combat.enemy_definition.scripted_moves[3].effects[0].amount == slam_amount
    combat = step(combat, EndTurn())
    assert combat.player_hp == roar_hp
    assert combat.player_vulnerable == 1
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
