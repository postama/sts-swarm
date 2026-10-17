"""A7 Exploder group draws both Spiker patterns without replacement."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import A7_EXPLODER_AND_FRIENDS, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.spiker_pool import POOL


def test_a7_exploder_and_friends_distinct_spikers_and_gold_reward():
    assert ENCOUNTERS[A7_EXPLODER_AND_FRIENDS.key] is A7_EXPLODER_AND_FRIENDS
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=17), RoomKind.COMBAT)
    combat = begin_combat(run, A7_EXPLODER_AND_FRIENDS)
    assert [member.definition.key for member in combat.enemy_members[:2]] == [
        "BGExploder", "BGRepulsor_3D"]
    assert {member.definition.key for member in combat.enemy_members[2:]} == {
        variant.key for variant in POOL.variants}
    assert combat.monster_variant_pools[POOL.key] == ()
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
    pool_tokens = [token for token in mechanic_tokens(A7_EXPLODER_AND_FRIENDS)
                   if token.kind == 188]
    assert len(pool_tokens) == 2
    assert {token.pool_group for token in pool_tokens} == {1}
    assert {token.pool_draws for token in pool_tokens} == {math.log1p(2)}
