"""The Repulsor led Beyond group uses D3, Exploder, and one pooled Spiker."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, REPULSOR_AND_FRIENDS
from spire_rl.game.content.board_game.encounters.spiker_pool import POOL
from spire_rl.game.content.board_game.potions.block_potion import POTION as BLOCK_POTION


def test_repulsor_and_friends_source_members_and_potion_reward():
    assert ENCOUNTERS[REPULSOR_AND_FRIENDS.key] is REPULSOR_AND_FRIENDS
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=11,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, REPULSOR_AND_FRIENDS)
    assert [member.definition.key for member in combat.enemy_members[:2]] == [
        "BGRepulsor_D3", "BGExploder"]
    assert combat.enemy_members[2].definition in POOL.variants
    assert len(combat.monster_variant_pools[POOL.key]) == 1
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
