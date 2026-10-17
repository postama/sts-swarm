"""The A7 Looter pair draws a medium Acid Slime and offers a potion."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import A7_LOOTER_AND_ACID_SLIME, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.a7_looter_and_acid_slime import make_a7_looter_and_acid_slime
from spire_rl.game.content.board_game.encounters.acid_slime_pool import POOL
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_a7_looter_and_acid_slime_ascension_pool_and_reward():
    encounter = A7_LOOTER_AND_ACID_SLIME
    assert ENCOUNTERS[encounter.key] is encounter
    assert encounter.enemies[0].key == "BGLooter_a7"
    assert encounter.enemies[0].hp == 7
    assert make_a7_looter_and_acid_slime(0).enemies[0].hp == 9
    run = enter_room(new_run((), {}, player_hp=10, monster_seed=11,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert combat.enemy_members[1].definition in POOL.variants
    assert len(combat.monster_variant_pools[POOL.key]) == 3
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.kind == 189 and token.probability == 0.25
               for token in mechanic_tokens(encounter)) == 4
