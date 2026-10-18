"""Die follow-up choices require the recorded result and the named potion."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION,
                                                       GAMBLERS_BREW)


EVENT = EventDefinition("die-choices", (
    EventOptionDefinition("roll", (
        Effect(EffectType.ROLL_EVENT_DIE, 4, Target.SELF),
    ), next_stage="decision"),
    EventOptionDefinition("accept", stage="decision"),
    EventOptionDefinition("brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    ), stage="decision", required_event_die_success=False,
        required_potion=GAMBLERS_BREW),
))


def _after_roll(seed, potions=()):
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed, potions=potions), RoomKind.EVENT), EVENT)
    return choose_event_option(state, "roll")


def test_failed_roll_exposes_brew_and_consumes_that_potion():
    failed = _after_roll(11, (BLOCK_POTION, GAMBLERS_BREW))
    assert available_event_options(failed) == ("accept", "brew")
    with pytest.raises(ValueError, match="named potion"):
        choose_event_option(failed, "brew", pay_potion_index=0)
    resolved = choose_event_option(failed, "brew")
    assert resolved.gold == 2
    assert resolved.potions == (BLOCK_POTION,)


def test_success_or_missing_brew_hides_followup():
    for state in (_after_roll(0, (GAMBLERS_BREW,)), _after_roll(11)):
        assert available_event_options(state) == ("accept",)
        with pytest.raises(ValueError, match="requires"):
            choose_event_option(state, "brew")


def test_guards_are_semantic_encoder_inputs():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 217 and token.resource == Resource.DIE_ROLL
               for token in tokens)
    assert any(token.kind == 218 and token.resource == Resource.OWNED_POTIONS
               for token in tokens)
    assert any(token.effect_type == EffectType.SELECT_DIE_ROLL
               for token in tokens)
    renamed = EventDefinition("other", (
        EventOptionDefinition("first", EVENT.options[0].effects,
                              next_stage="later"),
        EventOptionDefinition("second", stage="later"),
        EventOptionDefinition("third", EVENT.options[2].effects,
                              stage="later", required_event_die_success=False,
                              required_potion=GAMBLERS_BREW),
    ))
    assert mechanic_tokens(renamed) == tokens
