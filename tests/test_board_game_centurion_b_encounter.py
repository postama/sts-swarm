"""Centurion B uses the other fixed pattern and shared Healer pool."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (RoomKind, begin_combat, claim_gold_reward,
                           enter_room, finish_combat, new_run)
from spire_rl.game.content.board_game.encounters import (CENTURION_A,
                                                        CENTURION_B, ENCOUNTERS)
from spire_rl.game.content.board_game.encounters.healer_pool import POOL
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def _finish_group(run, encounter):
    combat = begin_combat(run, encounter)
    healer_key = combat.enemy_members[1].definition.key
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    return finish_combat(run, combat), healer_key


def test_centurion_b_draws_remaining_healer_and_offers_potion():
    assert ENCOUNTERS[CENTURION_B.key] is CENTURION_B
    assert CENTURION_B.enemies[0].key == "BGCenturion_3B"
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=8,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    run, first = _finish_group(run, CENTURION_A)
    run = enter_room(claim_gold_reward(run), RoomKind.COMBAT)
    run, second = _finish_group(run, CENTURION_B)
    assert set((first, second)) == {enemy.key for enemy in POOL.variants}
    assert run.monster_variant_pools[POOL.key] == ()
    assert run.pending_gold_rewards == (1,)
    assert run.pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.kind == 189 and token.probability == 0.5
               for token in mechanic_tokens(CENTURION_B)) == 2
