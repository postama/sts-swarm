"""Exact event die faces can be rerolled or adjusted once per relic."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.relics import (GAMBLING_CHIP,
                                                      THE_ABACUS, TOOLBOX)


EVENT = EventDefinition("die-face", (
    EventOptionDefinition("roll", (
        Effect(EffectType.ROLL_EVENT_DIE_FACE, 6, Target.SELF),
    ), next_stage="result"),
    EventOptionDefinition("low", stage="result",
                          required_event_die_faces=(1, 2)),
    EventOptionDefinition("chip", (
        Effect(EffectType.REROLL_DIE, 0, Target.SELF),
    ), stage="result", next_stage="result", required_relic=GAMBLING_CHIP,
        consumes_event_die_relic_effect=EffectType.REROLL_DIE),
    EventOptionDefinition("abacus", (
        Effect(EffectType.ADJUST_DIE_UP, 1, Target.SELF),
    ), stage="result", next_stage="result", required_relic=THE_ABACUS,
        consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP),
    EventOptionDefinition("toolbox", (
        Effect(EffectType.ADJUST_DIE_DOWN, 1, Target.SELF),
    ), stage="result", next_stage="result", required_relic=TOOLBOX,
        consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN),
    EventOptionDefinition("accept", stage="result"),
))


def _rolled(seed=3, relics=()):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed, relics=relics),
        RoomKind.EVENT), EVENT)
    return choose_event_option(started, "roll")


def test_face_roll_and_one_use_relic_options_are_deterministic():
    rolled = _rolled(relics=(GAMBLING_CHIP, THE_ABACUS, TOOLBOX))
    assert rolled == _rolled(relics=(GAMBLING_CHIP, THE_ABACUS, TOOLBOX))
    assert rolled.event_die_face == 1 and rolled.event_die_rolls == (1,)
    assert "low" in available_event_options(rolled)
    up = choose_event_option(rolled, "abacus")
    assert up.event_die_face == 2 and up.event_die_rolls == (1,)
    with pytest.raises(ValueError, match="already used"):
        choose_event_option(up, "abacus")
    down = choose_event_option(up, "toolbox")
    assert down.event_die_face == 1
    rerolled = choose_event_option(down, "chip")
    assert rerolled.event_die_face == 5 and rerolled.event_die_rolls == (1, 5)
    assert "low" not in available_event_options(rerolled)
    assert "chip" not in available_event_options(rerolled)
    with pytest.raises(ValueError, match="different die face"):
        choose_event_option(rerolled, "low")


def test_encoder_exposes_uniform_face_and_choice_constraints():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 221 and token.resource == Resource.DIE_ROLL
               and token.probability == 1 / 6 for token in tokens)
    assert sum(token.kind == 222 for token in tokens) == 2
    assert sum(token.kind == 223 for token in tokens) == 3
    with pytest.raises(ValueError, match="event die face"):
        Effect(EffectType.ROLL_EVENT_DIE_FACE, 4, Target.SELF)
