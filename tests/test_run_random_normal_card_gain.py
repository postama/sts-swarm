"""Random normal-card gains draw and consume physical reward copies."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, BACKFLIP


GAIN_TWO = Effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 2, Target.SELF)
EVENT = EventDefinition("draw", (EventOptionDefinition("take", (GAIN_TWO,)),))


def test_gain_draws_two_cards_and_removes_only_their_physical_copies():
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10,
        normal_reward_deck=(ANGER.key, BACKFLIP.key, ANGER.key),
        reward_card_catalog={ANGER.key: ANGER, BACKFLIP.key: BACKFLIP}),
        RoomKind.EVENT), EVENT)
    gained = choose_event_option(state, "take")
    assert gained.deck == (ANGER.key, BACKFLIP.key)
    assert gained.normal_reward_deck == (ANGER.key,)
    assert state.deck == ()


def test_gain_encodes_reward_source_and_master_deck_destination():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_NORMAL_CARDS
               and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_NORMAL_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    renamed = EventDefinition("renamed", (EventOptionDefinition("other", (GAIN_TWO,)),))
    assert mechanic_tokens(renamed) == tokens


def test_gain_rejects_zero_count_and_enemy_target():
    with pytest.raises(ValueError, match="random normal card gain"):
        Effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 0, Target.SELF)
    with pytest.raises(ValueError, match="random normal card gain"):
        Effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 1, Target.ENEMY)
