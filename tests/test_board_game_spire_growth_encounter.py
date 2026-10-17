"""Spire Growth encounter starts idle and awards gold plus potion."""

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SPIRE_GROWTH
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_spire_growth_encounter_opening_and_reward():
    assert ENCOUNTERS[SPIRE_GROWTH.key] is SPIRE_GROWTH
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, SPIRE_GROWTH)
    assert (combat.enemy_definition.key, combat.enemy_hp, combat.enemy_attack) == (
        "BGSerpent", 28, 0)
    combat = step(combat, EndTurn())
    assert combat.player_hp == 30
    assert combat.enemy_attack in (5, 6)
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
