"""The second hard Looter registration has the same gameplay pair."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import (ANOTHER_LOOTER_HARD,
                                                        ENCOUNTERS, LOOTER_HARD)
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_another_hard_looter_pair_has_same_mechanics_and_potion_reward():
    assert ENCOUNTERS[ANOTHER_LOOTER_HARD.key] is ANOTHER_LOOTER_HARD
    assert ANOTHER_LOOTER_HARD.enemies == LOOTER_HARD.enemies
    assert mechanic_tokens(ANOTHER_LOOTER_HARD) == mechanic_tokens(LOOTER_HARD)
    run = enter_room(new_run((), {}, player_hp=20,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, ANOTHER_LOOTER_HARD)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGLooter_hard", "BGMugger"]
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
