"""A source event can grant its second Curse draw and remove the first."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.cards import DOUBT, INJURY, PAIN
from spire_rl.game.content.board_game.relics import OMAMORI


EVENT = EventDefinition("second curse", (EventOptionDefinition("take", (
    Effect(EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST, 1, Target.SELF),
)),))


def _choose(deck, relics=()):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics, curse_deck=deck,
        curse_catalog={card.key: card for card in (INJURY, DOUBT, PAIN)}),
        RoomKind.EVENT), EVENT)
    return choose_event_option(started, "take")


def test_second_draw_is_gained_while_first_physical_copy_is_removed():
    result = _choose((INJURY.key, DOUBT.key, PAIN.key))
    assert result.deck == (DOUBT.key,)
    assert result.curse_deck == (PAIN.key, DOUBT.key)
    assert _choose((INJURY.key,)).deck == (INJURY.key,)
    assert _choose((INJURY.key,)).curse_deck == ()
    prevented = _choose((INJURY.key, DOUBT.key, PAIN.key), (OMAMORI,))
    assert prevented.deck == ()
    assert prevented.curse_deck == (PAIN.key, DOUBT.key)


def test_encoder_exposes_curse_kind_and_two_physical_draws():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert any(token.kind == 224 and token.resource == Resource.CURSE_REWARD_CARDS
               for token in tokens)
    with pytest.raises(ValueError, match="second rotating Curse"):
        Effect(EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST, 2, Target.SELF)
