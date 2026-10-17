"""Hard Looter and Mugger start with Thievery and reward a potion."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, LOOTER_HARD
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.powers.thievery import POWER as THIEVERY


def test_hard_looter_pair_has_source_hp_thievery_and_reward():
    assert ENCOUNTERS[LOOTER_HARD.key] is LOOTER_HARD
    run = enter_room(new_run((), {}, player_hp=20,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, LOOTER_HARD)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGLooter_hard", "BGMugger"]
    assert [member.hp for member in combat.enemy_members] == [10, 12]
    assert all(member.power_stacks.get(THIEVERY.key) == 2
               for member in combat.enemy_members)
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(LOOTER_HARD)) == 2
