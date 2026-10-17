"""Some Curse gains rotate the physical deck without removing its copy."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import INJURY, PARASITE
from spire_rl.game.content.board_game.relics import OMAMORI


GAIN = Effect(EffectType.GAIN_ROTATING_CURSES, 1, Target.SELF)
EVENT = EventDefinition("rotating curse", (
    EventOptionDefinition("take", (GAIN,)),
))


def test_rotating_curse_gain_keeps_drawn_copy_in_physical_deck():
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, curse_deck=(INJURY.key, PARASITE.key)),
        RoomKind.EVENT), EVENT)
    result = choose_event_option(state, "take")
    assert result.deck == (INJURY.key,)
    assert result.curse_deck == (PARASITE.key, INJURY.key)
    assert state.curse_deck == (INJURY.key, PARASITE.key)


def test_rotating_curse_still_rotates_if_omamori_blocks_obtain():
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=(OMAMORI,),
        curse_deck=(INJURY.key, PARASITE.key)), RoomKind.EVENT), EVENT)
    result = choose_event_option(state, "take")
    assert result.deck == ()
    assert result.curse_deck == (PARASITE.key, INJURY.key)


def test_rotating_curse_has_typed_master_deck_effect():
    assert any(token.effect_type == EffectType.GAIN_ROTATING_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_kind for token in mechanic_tokens(EVENT))
    with pytest.raises(ValueError, match="rotating Curse gain"):
        Effect(EffectType.GAIN_ROTATING_CURSES, 0, Target.SELF)
    with pytest.raises(ValueError, match="rotating Curse gain"):
        Effect(EffectType.GAIN_ROTATING_CURSES, 1, Target.ENEMY)
