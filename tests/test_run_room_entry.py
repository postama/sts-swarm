"""Room-entry relic effects depend on room kind and run region."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, Effect, EffectType, RelicDefinition, Resource,
                           RoomKind, RunRegion, Target, Trigger, TriggeredEffect,
                           advance_region, enter_room, new_run)


EVENT_RELIC = RelicDefinition("event-gold", (
    TriggeredEffect(Trigger.EVENT_ROOM_ENTERED, 1.0, (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    ), requires_non_ending_region=True),
))


def test_event_entry_grants_gold_outside_ending_only():
    state = new_run((), {}, player_hp=10, relics=(EVENT_RELIC,),
                    act_keys=frozenset(ActKey))
    assert enter_room(state, RoomKind.COMBAT).current_room == RoomKind.COMBAT
    first = enter_room(state, RoomKind.EVENT)
    assert (state.gold, first.gold) == (0, 2)
    city = advance_region(first, RunRegion.CITY)
    beyond = advance_region(city, RunRegion.BEYOND)
    ending = advance_region(beyond, RunRegion.ENDING)
    assert enter_room(ending, RoomKind.EVENT).gold == ending.gold
    assert ending.gold == 2
    assert enter_room(first, RoomKind.EVENT).gold == 4


def test_room_and_region_validation():
    state = new_run((), {}, player_hp=10)
    with pytest.raises(ValueError):
        advance_region(state, RunRegion.BEYOND)
    with pytest.raises(ValueError):
        enter_room(state, "event")
    with pytest.raises(ValueError):
        new_run((), {}, player_hp=10, region=5)
    with pytest.raises(ValueError):
        TriggeredEffect(Trigger.VICTORY, 1.0, (),
                        requires_non_ending_region=True)


def test_room_condition_is_explicit_in_relic_model_input():
    tokens = mechanic_tokens(EVENT_RELIC)
    assert any(token.trigger == Trigger.EVENT_ROOM_ENTERED for token in tokens)
    assert any(token.kind == 149 and token.resource == Resource.RUN_REGION
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(EVENT_RELIC).shape == (16,)
