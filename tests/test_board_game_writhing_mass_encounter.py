"""Writhing Mass encounter preserves its Reactive die table and potion reward."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, WRITHING_MASS
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.powers import REACTIVE


def test_writhing_mass_encounter_die_table_and_potion_reward():
    assert ENCOUNTERS[WRITHING_MASS.key] is WRITHING_MASS
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, WRITHING_MASS)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGWrithingMass", 27)
    assert combat.enemy_power_stacks[REACTIVE.key] == 1
    assert {roll for move in combat.enemy_definition.moves for roll in move.rolls} == set(range(1, 7))
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
