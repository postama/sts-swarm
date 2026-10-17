"""A7 Repulsor group replaces the Spiker with a Spheric Guardian."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import A7_REPULSOR_AND_FRIENDS, ENCOUNTERS
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_a7_repulsor_and_friends_source_members_and_potion_reward():
    assert ENCOUNTERS[A7_REPULSOR_AND_FRIENDS.key] is A7_REPULSOR_AND_FRIENDS
    run = enter_room(new_run((), {}, player_hp=20,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, A7_REPULSOR_AND_FRIENDS)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGRepulsor_D3", "BGExploder", "BGSphericGuardian"]
    guardian = combat.enemy_members[2]
    assert guardian.hp == 5
    assert guardian.block == 10
    assert guardian.barricade
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
