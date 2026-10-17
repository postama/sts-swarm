"""The two Louse group combines a fixed Red with a drawn Green pattern."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, TWO_LOUSE
from spire_rl.game.content.board_game.encounters.green_louse_pool import POOL
from spire_rl.game.content.board_game.enemies import RED_LOUSE


def test_two_louse_uses_both_source_patterns_and_gold_reward():
    assert ENCOUNTERS[TWO_LOUSE.key] is TWO_LOUSE
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=7), RoomKind.COMBAT)
    combat = begin_combat(run, TWO_LOUSE)
    assert combat.enemy_definition == RED_LOUSE
    assert combat.enemy_members[1].definition in POOL.variants
    assert len(combat.monster_variant_pools[POOL.key]) == 1
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert sum(token.kind == 189 and token.probability == 0.5
               for token in mechanic_tokens(TWO_LOUSE)) == 2
