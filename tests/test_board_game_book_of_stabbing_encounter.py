"""Book of Stabbing elite encounter selects ascension attacks and reward."""

import pytest

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import BOOK_OF_STABBING, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.book_of_stabbing import make_book_of_stabbing_encounter
from spire_rl.game.content.board_game.powers import PAINFUL_STABS


@pytest.mark.parametrize("ascension,key,hp,opening", (
    (0, "BGBookOfStabbing", 30, "double_stab"),
    (1, "BGBookOfStabbing_a1", 35, "big_stab"),
    (12, "BGBookOfStabbing_a12", 36, "big_stab"),
))
def test_book_of_stabbing_encounter_ascension_and_elite_reward(
        ascension, key, hp, opening):
    encounter = make_book_of_stabbing_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is BOOK_OF_STABBING
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_power_stacks[PAINFUL_STABS.key] == 1
    assert combat.enemy_definition.scripted_moves[0].key == opening
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
