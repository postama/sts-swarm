"""Large Slime selects its A7 form, summons, and gives gold plus potion."""

import pytest

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, LARGE_SLIME
from spire_rl.game.content.board_game.encounters.large_slime import make_large_slime_encounter
from spire_rl.game.content.board_game.potions import BLOCK_POTION


@pytest.mark.parametrize("ascension,key,hp,splash", (
    (0, "BGAcidSlime_L", 8, 1), (7, "BGAcidSlime_L_a7", 9, 2),
))
def test_large_slime_encounter_ascension_summon_and_reward(
        ascension, key, hp, splash):
    encounter = make_large_slime_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is LARGE_SLIME
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    combat = step(combat, EndTurn())
    assert combat.player_hp == 30 - splash
    combat = step(step(combat, EndTurn()), EndTurn())
    assert len(combat.enemy_members) == 2
    assert combat.enemy_members[1].definition.key.startswith("BGAcidSlime_M_")
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
