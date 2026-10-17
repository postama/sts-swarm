"""Cultist and Louse share the run's Green Louse pattern pool."""

from spire_rl.game import (RoomKind, begin_combat, claim_gold_reward, enter_room,
                           finish_combat, new_run)
from spire_rl.game.content.board_game.encounters import (CULTIST_AND_LOUSE,
                                                        ENCOUNTERS, TWO_LOUSE)
from spire_rl.game.content.board_game.encounters.green_louse_pool import POOL
from spire_rl.game.content.board_game.enemies import CULTIST


def _finish_group(run, encounter):
    combat = begin_combat(run, encounter)
    green_key = combat.enemy_members[1].definition.key
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    return finish_combat(run, combat), green_key


def test_cultist_and_louse_uses_remaining_green_pattern_after_two_louse():
    assert ENCOUNTERS[CULTIST_AND_LOUSE.key] is CULTIST_AND_LOUSE
    assert CULTIST_AND_LOUSE.enemies[0] == CULTIST
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=5), RoomKind.COMBAT)
    run, first = _finish_group(run, TWO_LOUSE)
    assert run.monster_variant_pools[POOL.key]
    run = claim_gold_reward(run)
    run = enter_room(run, RoomKind.COMBAT)
    run, second = _finish_group(run, CULTIST_AND_LOUSE)
    assert first != second
    assert set((first, second)) == {enemy.key for enemy in POOL.variants}
    assert run.monster_variant_pools[POOL.key] == ()
    assert run.pending_gold_rewards == (1,)
