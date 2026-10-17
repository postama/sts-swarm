"""Solo Spheric Guardian starts with persistent Block and awards one gold."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SPHERIC_GUARDIAN


def test_spheric_guardian_encounter_block_and_reward():
    assert ENCOUNTERS[SPHERIC_GUARDIAN.key] is SPHERIC_GUARDIAN
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, SPHERIC_GUARDIAN)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (
        "BGSphericGuardian", 5)
    assert (combat.enemy_block, combat.enemy_barricade) == (10, True)
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
