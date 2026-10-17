"""Small Slimes combine a fixed member with a drawn Acid Slime pattern."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import EASY_SMALL_SLIMES, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.acid_slime_pool import POOL
from spire_rl.game.content.board_game.enemies import SPIKE_SLIME_SMALL
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_easy_small_slimes_group_draws_pattern_and_offers_potion():
    assert ENCOUNTERS[EASY_SMALL_SLIMES.key] is EASY_SMALL_SLIMES
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=22,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, EASY_SMALL_SLIMES)
    assert len(combat.enemy_members) == 2
    assert combat.enemy_definition == SPIKE_SLIME_SMALL
    assert combat.enemy_members[1].definition in POOL.variants
    assert len(combat.monster_variant_pools[POOL.key]) == 3
    assert run.monster_variant_pools == {}
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert finished.monster_variant_pools == combat.monster_variant_pools
    tokens = mechanic_tokens(EASY_SMALL_SLIMES)
    assert sum(token.kind == 189 and token.probability == 0.25
               for token in tokens) == 4
    assert sum(token.entity_type == 3 for token in tokens) == 5
