"""Pinned Act boss lists resolve to board-game encounter definitions."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Resource, RoomKind, RunRegion, advance_region,
                           draw_next_encounter, new_run)
from spire_rl.game.content.board_game.boss_encounters import BOSS_FACTORIES
from spire_rl.game.encounter_deck import shuffled_boss_encounter_deck
from spire_rl.game.rng import RNG


@pytest.mark.parametrize("region,expected", (
    (RunRegion.EXORDIUM, {"BoardGame:TheGuardian", "BoardGame:Hexaghost",
                          "BoardGame:SlimeBoss"}),
    (RunRegion.CITY, {"BoardGame:Automaton", "BoardGame:Collector",
                      "BoardGame:Champ"}),
    (RunRegion.BEYOND, {"BoardGame:Awakened One", "BoardGame:Time Eater",
                        "BoardGame:Donu and Deca"}),
    (RunRegion.ENDING, {"BoardGame:The Heart"}),
))
def test_source_boss_lists_have_playable_definitions(region, expected):
    bosses = shuffled_boss_encounter_deck(region, RNG(37))
    assert len(bosses) == 3
    assert set(bosses) == expected
    assert set(bosses) <= BOSS_FACTORIES.keys()
    assert bosses == shuffled_boss_encounter_deck(region, RNG(37))


@pytest.mark.parametrize("region", (RunRegion.EXORDIUM, RunRegion.CITY,
                                    RunRegion.BEYOND))
def test_boss_draw_consumes_one_and_uses_ascension_variant(region):
    state = new_run((), {}, player_hp=20, region=region,
                    ascension=11, monster_seed=43)
    first_key = state.boss_encounter_deck[0]
    drawn, boss = draw_next_encounter(state, RoomKind.BOSS)
    assert boss == BOSS_FACTORIES[first_key](11)
    assert drawn.boss_encounter_deck == state.boss_encounter_deck[1:]
    assert drawn.normal_encounter_deck == state.normal_encounter_deck
    assert drawn.elite_encounter_deck == state.elite_encounter_deck
    assert any(token.resource == Resource.ENEMY_HP
               for token in mechanic_tokens(boss))
    assert state.boss_encounter_deck == shuffled_boss_encounter_deck(
        region, RNG(43))


def test_entering_next_act_refreshes_boss_list():
    state = new_run((), {}, player_hp=10, monster_seed=9)
    first, _ = draw_next_encounter(state, RoomKind.BOSS)
    second, _ = draw_next_encounter(first, RoomKind.BOSS)
    assert len(second.boss_encounter_deck) == 1
    city = advance_region(second, RunRegion.CITY)
    assert set(city.boss_encounter_deck) == {
        "BoardGame:Automaton", "BoardGame:Collector", "BoardGame:Champ"}
    assert len(state.boss_encounter_deck) == 3
    assert city == advance_region(second, RunRegion.CITY)


def test_exhausted_boss_list_cannot_repeat_a_boss():
    state = new_run((), {}, player_hp=10, boss_encounter_deck=(
        "BoardGame:Hexaghost",))
    drawn, boss = draw_next_encounter(state, RoomKind.BOSS)
    assert boss.key == "BoardGame:Hexaghost"
    assert drawn.boss_encounter_deck == ()
    with pytest.raises(ValueError, match="boss encounter deck is empty"):
        draw_next_encounter(drawn, RoomKind.BOSS)
