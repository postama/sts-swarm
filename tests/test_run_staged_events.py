"""An event can expose a second choice after its introductory action."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)


EVENT = EventDefinition("staged", (
    EventOptionDefinition("draw", (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    ), next_stage="claim"),
    EventOptionDefinition("take", stage="claim"),
    EventOptionDefinition("decline", (
        Effect(EffectType.LOSE_GOLD, 1, Target.SELF),
    ), stage="claim"),
))


def test_options_change_stage_without_resolving_event_early():
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10), RoomKind.EVENT), EVENT)
    assert started.event_stage == "intro"
    assert available_event_options(started) == ("draw",)
    with pytest.raises(ValueError, match="unknown event option"):
        choose_event_option(started, "take")
    advanced = choose_event_option(started, "draw")
    assert advanced.gold == 2
    assert advanced.active_event is EVENT and not advanced.event_resolved
    assert advanced.event_stage == "claim"
    assert available_event_options(advanced) == ("take", "decline")
    completed = choose_event_option(advanced, "decline")
    assert completed.gold == 1
    assert completed.active_event is None and completed.event_resolved
    assert completed.event_stage is None


def test_stage_structure_is_encoded_without_using_stage_names():
    tokens = mechanic_tokens(EVENT)
    assert sum(token.kind == 211 for token in tokens) == 3
    assert sum(token.kind == 212 for token in tokens) == 1
    renamed = EventDefinition("renamed", (
        EventOptionDefinition("first", EVENT.options[0].effects,
                              next_stage="other"),
        EventOptionDefinition("second", stage="other"),
        EventOptionDefinition("third", EVENT.options[2].effects,
                              stage="other"),
    ))
    assert mechanic_tokens(renamed) == tokens
    with pytest.raises(ValueError, match="event stages"):
        EventDefinition("invalid", (EventOptionDefinition(
            "move", next_stage="missing"),))
