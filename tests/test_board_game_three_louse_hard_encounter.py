"""Hard Louse group keeps both fixed Red patterns and Green pool draw."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THREE_LOUSE_HARD
from spire_rl.game.content.board_game.encounters.green_louse_pool import POOL
from spire_rl.game.content.board_game.enemies.red_louse import EASY_21S, HARD_S22


def test_hard_louse_group_has_source_order_and_reward():
    assert ENCOUNTERS[THREE_LOUSE_HARD.key] is THREE_LOUSE_HARD
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=3), RoomKind.COMBAT)
    combat = begin_combat(run, THREE_LOUSE_HARD)
    assert combat.enemy_definition == HARD_S22
    assert combat.enemy_members[1].definition in POOL.variants
    assert combat.enemy_members[2].definition == EASY_21S
    assert len(combat.monster_variant_pools[POOL.key]) == 1
    assert [member.hp for member in combat.enemy_members] == [4, 3, 3]
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    combat.enemy_members[2].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(THREE_LOUSE_HARD)) == 4
