"""Chosen and Byrd pairs the 16-HP Chosen with a pooled Flight enemy."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import CHOSEN_AND_BYRD, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.byrd_pool import POOL
from spire_rl.game.content.board_game.powers.flight import POWER as FLIGHT


def test_chosen_and_byrd_uses_source_hp_pattern_pool_and_reward():
    assert ENCOUNTERS[CHOSEN_AND_BYRD.key] is CHOSEN_AND_BYRD
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=12), RoomKind.COMBAT)
    combat = begin_combat(run, CHOSEN_AND_BYRD)
    assert combat.enemy_definition.key == "BGChosen_hp16"
    assert combat.enemy_hp == 16
    assert combat.enemy_members[1].definition in POOL.variants
    assert combat.enemy_members[1].power_stacks.get(FLIGHT.key) == 1
    assert len(combat.monster_variant_pools[POOL.key]) == 2
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (2,)
    assert sum(token.kind == 189 and token.probability == 1 / 3
               for token in mechanic_tokens(CHOSEN_AND_BYRD)) == 3
