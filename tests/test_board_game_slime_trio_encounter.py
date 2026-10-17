"""Slime Trio consumes two independent summon pools."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SLIME_TRIO
from spire_rl.game.content.board_game.encounters.acid_slime_pool import POOL as ACID_POOL
from spire_rl.game.content.board_game.encounters.spike_slime_pool import POOL as SPIKE_POOL
from spire_rl.game.content.board_game.enemies import SPIKE_SLIME_SMALL


def test_slime_trio_draws_both_medium_patterns_and_yields_gold():
    assert ENCOUNTERS[SLIME_TRIO.key] is SLIME_TRIO
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=9), RoomKind.COMBAT)
    combat = begin_combat(run, SLIME_TRIO)
    assert combat.enemy_definition == SPIKE_SLIME_SMALL
    assert combat.enemy_members[1].definition in ACID_POOL.variants
    assert combat.enemy_members[2].definition in SPIKE_POOL.variants
    assert len(combat.monster_variant_pools[ACID_POOL.key]) == 3
    assert len(combat.monster_variant_pools[SPIKE_POOL.key]) == 3
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    combat.enemy_members[2].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == ()
    tokens = mechanic_tokens(SLIME_TRIO)
    assert sum(token.kind == 189 and token.probability == 0.25
               for token in tokens) == 8
