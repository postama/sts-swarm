"""The Cultist and Spike Slime group draws one of four pinned patterns."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import (CULTIST_AND_SPIKE_SLIME,
                                                        ENCOUNTERS)
from spire_rl.game.content.board_game.encounters.spike_slime_pool import POOL
from spire_rl.game.content.board_game.enemies import CULTIST
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_cultist_and_spike_slime_source_members_and_rewards():
    assert ENCOUNTERS[CULTIST_AND_SPIKE_SLIME.key] is CULTIST_AND_SPIKE_SLIME
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=13,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, CULTIST_AND_SPIKE_SLIME)
    assert combat.enemy_definition == CULTIST
    assert combat.enemy_members[1].definition in POOL.variants
    assert len(combat.monster_variant_pools[POOL.key]) == 3
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.kind == 189 and token.probability == 0.25
               for token in mechanic_tokens(CULTIST_AND_SPIKE_SLIME)) == 4
