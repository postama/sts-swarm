"""Three Byrds draw twice without replacement from the City pool."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THREE_BYRDS
from spire_rl.game.content.board_game.encounters.byrd_pool import POOL
from spire_rl.game.content.board_game.powers.flight import POWER as FLIGHT


def test_three_byrds_fixed_and_distinct_pooled_patterns_with_gold_reward():
    assert ENCOUNTERS[THREE_BYRDS.key] is THREE_BYRDS
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=19), RoomKind.COMBAT)
    combat = begin_combat(run, THREE_BYRDS)
    assert combat.enemy_definition.key == "BGByrd_1S3_5"
    drawn = [member.definition.key for member in combat.enemy_members[1:]]
    assert len(set(drawn)) == 2
    assert set(drawn) <= {enemy.key for enemy in POOL.variants}
    assert len(combat.monster_variant_pools[POOL.key]) == 1
    assert all(member.power_stacks.get(FLIGHT.key) == 1
               for member in combat.enemy_members)
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    combat.enemy_members[2].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
    pool_tokens = [token for token in mechanic_tokens(THREE_BYRDS)
                   if token.kind == 188]
    assert len(pool_tokens) == 2
    assert {token.pool_group for token in pool_tokens} == {1}
    assert {token.pool_draws for token in pool_tokens} == {math.log1p(2)}
