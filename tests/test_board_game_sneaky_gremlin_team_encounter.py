"""Sneaky Gremlin's team starts with two summons and gives gold plus potion."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SNEAKY_GREMLIN_TEAM
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_sneaky_gremlin_team_summons_and_reward():
    assert ENCOUNTERS[SNEAKY_GREMLIN_TEAM.key] is SNEAKY_GREMLIN_TEAM
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, SNEAKY_GREMLIN_TEAM, seed=2)
    assert combat.enemy_definition.key == "BGGremlinSneaky_leader"
    assert len(combat.enemy_members) == 3
    assert all(member.summoner_index == 0 for member in combat.enemy_members[1:])
    assert len(combat.summon_pools["gremlin_team"]) == 6
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
