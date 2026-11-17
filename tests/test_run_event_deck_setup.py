"""Physical Event composition, shuffle, and Act replacement."""

from collections import Counter
from dataclasses import replace

import pytest

from spire_rl.game import ActKey, RoomKind, RunRegion, advance_region, enter_room, new_run
from spire_rl.game.content.board_game.events import (EVENTS, HALLWAY_ENCOUNTER,
                                                      MERCHANT_ENCOUNTER,
                                                      SENSORY_STONE)
from spire_rl.game.event_deck import event_pool


@pytest.mark.parametrize("region,base,ascension", [
    (RunRegion.EXORDIUM, 12, 6),
    (RunRegion.CITY, 14, 5),
    (RunRegion.BEYOND, 11, 2),
    (RunRegion.ENDING, 0, 0),
])
def test_physical_event_counts_and_unlock(region, base, ascension):
    normal = event_pool(region, 0)
    harder = event_pool(region, 3)
    assert len(normal) == base
    assert len(harder) == base + ascension
    assert set(harder) <= EVENTS.keys()
    assert event_pool(region, 2) == normal
    unlocked = event_pool(region, 3, colorless_unlocked=True)
    assert len(unlocked) == len(harder) + (region == RunRegion.BEYOND)
    assert (SENSORY_STONE.key in unlocked) == (region == RunRegion.BEYOND)


def test_ascension_3_encounter_card_multiplicity():
    assert Counter(event_pool(RunRegion.EXORDIUM, 3))[HALLWAY_ENCOUNTER.key] == 2
    assert Counter(event_pool(RunRegion.CITY, 3))[HALLWAY_ENCOUNTER.key] == 2
    assert Counter(event_pool(RunRegion.BEYOND, 3))[HALLWAY_ENCOUNTER.key] == 1
    for region in (RunRegion.EXORDIUM, RunRegion.CITY, RunRegion.BEYOND):
        assert Counter(event_pool(region, 3))[MERCHANT_ENCOUNTER.key] == 1


def test_seeded_run_draws_and_replaces_event_deck_at_each_act():
    initial = new_run((), {}, player_hp=10, ascension=3,
                      event_deck_seed=41, colorless_events_unlocked=True)
    assert initial == new_run((), {}, player_hp=10, ascension=3,
                              event_deck_seed=41,
                              colorless_events_unlocked=True)
    assert Counter(initial.event_deck) == Counter(event_pool(RunRegion.EXORDIUM, 3))
    drawn = enter_room(initial, RoomKind.EVENT)
    assert len(drawn.event_deck) < len(initial.event_deck)
    city = advance_region(drawn, RunRegion.CITY)
    assert Counter(city.event_deck) == Counter(event_pool(RunRegion.CITY, 3))
    assert city.event_discard == ()
    beyond = advance_region(city, RunRegion.BEYOND)
    assert Counter(beyond.event_deck) == Counter(event_pool(
        RunRegion.BEYOND, 3, colorless_unlocked=True))
    ending = advance_region(replace(beyond, act_keys=frozenset(ActKey)),
                            RunRegion.ENDING)
    assert ending.event_deck == ()


def test_explicit_event_deck_stays_under_caller_control():
    state = new_run((), {}, player_hp=10, event_deck=(SENSORY_STONE.key,))
    city = advance_region(state, RunRegion.CITY)
    assert city.event_deck == (SENSORY_STONE.key,)
    with pytest.raises(ValueError, match="seed"):
        new_run((), {}, player_hp=10, event_deck=(), event_deck_seed=1)


def test_seeded_event_deck_checks_custom_catalog_on_act_change():
    catalog = {key: EVENTS[key] for key in event_pool(RunRegion.EXORDIUM, 0)}
    state = new_run((), {}, player_hp=10, event_deck_seed=4,
                    event_catalog=catalog)
    with pytest.raises(ValueError, match="destination Event deck"):
        advance_region(state, RunRegion.CITY)
    assert Counter(state.event_deck) == Counter(event_pool(RunRegion.EXORDIUM, 0))
