"""Physical encounter lists and deterministic event draws."""

from collections import Counter

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EventDefinition, EventOptionDefinition, RoomKind,
                           RunRegion, advance_region, available_event_options,
                           choose_event_option, draw_next_encounter, enter_room,
                           new_run, start_event)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS
from spire_rl.game.encounter_deck import shuffled_encounter_decks
from spire_rl.game.rng import RNG


@pytest.mark.parametrize("region,normal_count", [
    (RunRegion.EXORDIUM, 13), (RunRegion.CITY, 12),
    (RunRegion.BEYOND, 10), (RunRegion.ENDING, 3),
])
@pytest.mark.parametrize("ascension", [0, 7])
def test_source_encounter_lists_are_defined_and_replayable(region, normal_count, ascension):
    normal, elite = shuffled_encounter_decks(region, ascension, RNG(42))
    assert len(normal) == normal_count
    assert len(elite) == 3
    assert set(normal + elite) <= ENCOUNTERS.keys()
    assert (normal, elite) == shuffled_encounter_decks(region, ascension, RNG(42))
    if region != RunRegion.ENDING:
        assert len(Counter(normal)) == normal_count
        assert len(Counter(elite)) == 3
    if region == RunRegion.EXORDIUM:
        assert normal[0] in {"BoardGame:Easy Small Slimes", "BoardGame:Jaw Worm (Easy)",
                             "BGCultist", "BoardGame:2 Louse"}
    if region == RunRegion.ENDING:
        assert normal == elite == ("BoardGame:Shield and Spear",) * 3


def test_ascension_replaces_two_strong_encounters():
    for region in (RunRegion.EXORDIUM, RunRegion.CITY, RunRegion.BEYOND):
        low, _ = shuffled_encounter_decks(region, 0, RNG(1))
        high, _ = shuffled_encounter_decks(region, 7, RNG(1))
        assert len(set(low) - set(high)) == len(set(high) - set(low)) == 2


def test_draw_consumes_top_of_only_selected_deck_and_region_refreshes():
    state = new_run((), {}, player_hp=10, encounter_seed=23)
    top = state.normal_encounter_deck[0]
    drawn, encounter = draw_next_encounter(state, RoomKind.COMBAT)
    assert encounter.key == top
    assert drawn.normal_encounter_deck == state.normal_encounter_deck[1:]
    assert drawn.elite_encounter_deck == state.elite_encounter_deck
    city = advance_region(drawn, RunRegion.CITY)
    assert len(city.normal_encounter_deck) == 12
    assert len(city.elite_encounter_deck) == 3
    assert city == advance_region(drawn, RunRegion.CITY)
    with pytest.raises(ValueError, match="normal or elite"):
        draw_next_encounter(state, RoomKind.EVENT)


def test_event_draw_uses_deck_and_native_reward():
    event = EventDefinition("deck draw", (
        EventOptionDefinition("fight", encounter_deck=RoomKind.ELITE),))
    state = new_run((), {}, player_hp=10)
    elite_top = state.elite_encounter_deck[0]
    state = start_event(enter_room(state, RoomKind.EVENT), event)
    assert available_event_options(state) == ("fight",)
    state = choose_event_option(state, "fight")
    assert state.pending_event_encounter.key == elite_top
    assert state.pending_event_encounter_reward == ENCOUNTERS[elite_top].reward
    assert len(state.elite_encounter_deck) == 2
    assert any(token.kind == 225 and token.room_kind == RoomKind.ELITE
               for token in mechanic_tokens(event))
    empty = new_run((), {}, player_hp=10, elite_encounter_deck=())
    empty = start_event(enter_room(empty, RoomKind.EVENT), event)
    assert available_event_options(empty) == ()
