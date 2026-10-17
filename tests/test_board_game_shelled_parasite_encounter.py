"""The solo Shelled Parasite encounter retains its turn script and reward."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SHELLED_PARASITE
from spire_rl.game.content.board_game.encounters.shelled_parasite import make_shelled_parasite_encounter
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_shelled_parasite_opening_and_potion_reward():
    assert ENCOUNTERS[SHELLED_PARASITE.key] is SHELLED_PARASITE
    assert make_shelled_parasite_encounter(7).enemies[0].hp == 16
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, SHELLED_PARASITE)
    assert combat.enemy_hp == 18
    acted = step(combat, EndTurn())
    assert (acted.player_hp, acted.enemy_block) == (26, 2)
    acted.enemy_hp = 0
    assert finish_combat(run, acted).pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(SHELLED_PARASITE)) == 1
