"""Direct rare-card gains draw and consume physical reward copies."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import FEED, OFFERING


GAIN_TWO = Effect(EffectType.GAIN_RANDOM_RARE_CARDS, 2, Target.SELF)
EVENT = EventDefinition("draw", (EventOptionDefinition("take", (GAIN_TWO,)),))


def test_gain_draws_two_rare_cards_and_removes_their_physical_copies():
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10,
        rare_reward_deck=(FEED.key, OFFERING.key, FEED.key),
        reward_card_catalog={FEED.key: FEED, OFFERING.key: OFFERING}),
        RoomKind.EVENT), EVENT)
    gained = choose_event_option(state, "take")
    assert gained.deck == (FEED.key, OFFERING.key)
    assert gained.rare_reward_deck == (FEED.key,)
    assert gained.pending_rare_card_options == ()


def test_gain_encodes_source_and_master_deck_destination():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RARE_CARDS
               and token.resource == Resource.RARE_REWARD_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RARE_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)


def test_gain_rejects_zero_count_and_enemy_target():
    with pytest.raises(ValueError, match="random rare card gain"):
        Effect(EffectType.GAIN_RANDOM_RARE_CARDS, 0, Target.SELF)
    with pytest.raises(ValueError, match="random rare card gain"):
        Effect(EffectType.GAIN_RANDOM_RARE_CARDS, 1, Target.ENEMY)
