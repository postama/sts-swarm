"""Chosen and Cultist use the 14 HP Chosen and reward gold plus potion."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import CHOSEN_AND_CULTIST, ENCOUNTERS
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_chosen_and_cultist_source_members_and_reward():
    assert ENCOUNTERS[CHOSEN_AND_CULTIST.key] is CHOSEN_AND_CULTIST
    run = enter_room(new_run((), {}, player_hp=20,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, CHOSEN_AND_CULTIST)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGChosen", "BGCultist"]
    assert [member.hp for member in combat.enemy_members] == [14, 9]
    assert combat.enemy_members[1].ritual == 1
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(CHOSEN_AND_CULTIST)) == 2
