"""Solo Snake Plant preserves its multi hit die table and one gold reward."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SNAKE_PLANT


def test_snake_plant_encounter_moves_and_reward():
    assert ENCOUNTERS[SNAKE_PLANT.key] is SNAKE_PLANT
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, SNAKE_PLANT)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGSnakePlant", 17)
    assert [move.rolls for move in combat.enemy_definition.moves] == [
        (1, 2, 3, 4), (5, 6)]
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)


def test_snake_plant_run_encounter_selects_ascension_seven_area_variant():
    low = enter_room(new_run((), {}, player_hp=30, ascension=6), RoomKind.COMBAT)
    high = enter_room(new_run((), {}, player_hp=30, ascension=7), RoomKind.COMBAT)
    assert begin_combat(low, SNAKE_PLANT).enemy_definition.key == "BGSnakePlant"
    high_combat = begin_combat(high, SNAKE_PLANT)
    assert high_combat.enemy_definition.key == "BGSnakePlant_A7"
    assert high_combat.encounter_reward_key == SNAKE_PLANT.key
