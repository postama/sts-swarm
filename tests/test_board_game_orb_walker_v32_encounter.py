"""The v3.2 encounter fixes laser to rolls 1-3 and claw to rolls 4-6."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, ORB_WALKER_V32


def test_orb_walker_v32_fixed_pattern_and_gold_reward():
    assert ENCOUNTERS[ORB_WALKER_V32.key] is ORB_WALKER_V32
    run = enter_room(new_run((), {}, player_hp=20), RoomKind.COMBAT)
    combat = begin_combat(run, ORB_WALKER_V32)
    assert combat.enemy_definition.key == "BGOrb Walker_32"
    assert combat.enemy_hp == 22
    assert combat.enemy_power_stacks == {"BGOrbWalkerPower": 1}
    assert [move.key for move in combat.enemy_definition.moves] == [
        "laser_dazed", "claw_strength"]
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
