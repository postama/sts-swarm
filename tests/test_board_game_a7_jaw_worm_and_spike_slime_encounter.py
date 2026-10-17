"""The A7 pair uses Jaw Worm difficulty 3 and a drawn Spike Slime pattern."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import (A7_JAW_WORM_AND_SPIKE_SLIME,
                                                        ENCOUNTERS)
from spire_rl.game.content.board_game.encounters.spike_slime_pool import POOL


def test_a7_jaw_worm_and_spike_slime_source_variants_and_gold():
    encounter = A7_JAW_WORM_AND_SPIKE_SLIME
    assert ENCOUNTERS[encounter.key] is encounter
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=18), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert combat.enemy_definition.key == "BGJawWorm_d3"
    assert combat.enemy_hp == 7
    assert combat.enemy_members[1].definition in POOL.variants
    assert len(combat.monster_variant_pools[POOL.key]) == 3
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert sum(token.kind == 189 and token.probability == 0.25
               for token in mechanic_tokens(encounter)) == 4
