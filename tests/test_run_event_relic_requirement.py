"""Event choices can require an owned relic without tensorizing its name."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RelicDefinition, Resource,
                           RoomKind, Target, Trigger, TriggeredEffect,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)


RELIC = RelicDefinition("required relic", (
    TriggeredEffect(Trigger.COMBAT_START, 1.0, (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    )),
))
EVENT = EventDefinition("gate", (
    EventOptionDefinition("wear", (
        Effect(EffectType.GAIN_GOLD, 6, Target.SELF),
    ), required_relic=RELIC),
    EventOptionDefinition("leave"),
))


def test_relic_gated_option_is_unavailable_without_owned_relic():
    missing = start_event(enter_room(new_run((), {}, player_hp=10),
                                     RoomKind.EVENT), EVENT)
    assert available_event_options(missing) == ("leave",)
    with pytest.raises(ValueError, match="owned relic"):
        choose_event_option(missing, "wear")
    owned = start_event(enter_room(new_run((), {}, player_hp=10,
                                           relics=(RELIC,)), RoomKind.EVENT), EVENT)
    assert available_event_options(owned) == ("wear", "leave")
    assert choose_event_option(owned, "wear").gold == 6


def test_relic_gate_encodes_required_mechanics_without_names():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 196 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
    renamed = RelicDefinition("renamed", RELIC.triggered_effects)
    other = EventDefinition("other", (
        EventOptionDefinition("different", EVENT.options[0].effects,
                              required_relic=renamed),
        EventOptionDefinition("else"),
    ))
    assert mechanic_tokens(other) == tokens
    with pytest.raises(ValueError, match="valid effects"):
        EventOptionDefinition("invalid", required_relic="name")
