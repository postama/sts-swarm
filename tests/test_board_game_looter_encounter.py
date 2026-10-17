"""Solo Looter selects A7 HP and rewards a potion when defeated."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, LOOTER
from spire_rl.game.content.board_game.encounters.looter import make_looter_encounter
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.powers import THIEVERY


@pytest.mark.parametrize("ascension,key,hp", (
    (0, "BGLooter", 9), (7, "BGLooter_a7", 7),
))
def test_looter_encounter_ascension_and_potion_reward(ascension, key, hp):
    encounter = make_looter_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is LOOTER
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_power_stacks[THIEVERY.key] == 2
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
