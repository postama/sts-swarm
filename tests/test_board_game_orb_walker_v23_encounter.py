"""The v2.3 encounter fixes claw to rolls 1-3 and laser to rolls 4-6."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, ORB_WALKER_V23


def test_orb_walker_v23_fixed_pattern_and_gold_reward():
    assert ENCOUNTERS[ORB_WALKER_V23.key] is ORB_WALKER_V23
    run = enter_room(new_run((), {}, player_hp=20), RoomKind.COMBAT)
    combat = begin_combat(run, ORB_WALKER_V23)
    assert combat.enemy_definition.key == "BGOrb Walker_23"
    assert combat.enemy_hp == 22
    assert combat.enemy_power_stacks == {"BGOrbWalkerPower": 1}
    assert [move.key for move in combat.enemy_definition.moves] == [
        "claw_strength", "laser_dazed"]
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
