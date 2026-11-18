"""Random normal-card gains draw and consume physical reward copies."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, BACKFLIP
from spire_rl.game.normal_reward_deck import golden_ticket_key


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


def test_gain_consumes_ticket_reward_and_next_normal_draw_in_order():
    ticket = golden_ticket_key(BoardGameClass.IRONCLAD)
    run = new_run(
        (), {}, player_hp=10,
        normal_reward_deck=(ticket, BACKFLIP.key, ANGER.key, BACKFLIP.key),
        rare_reward_deck=(ANGER.key, BACKFLIP.key),
        reward_card_catalog={ANGER.key: ANGER, BACKFLIP.key: BACKFLIP})
    state = start_event(enter_room(run, RoomKind.EVENT), EVENT)

    gained = choose_event_option(state, "take")

    assert gained.deck == (ANGER.key, BACKFLIP.key)
    assert gained.normal_reward_deck == (ANGER.key, BACKFLIP.key, ticket)
    assert gained.rare_reward_deck == (BACKFLIP.key,)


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


@pytest.mark.parametrize(("normal", "rare"), [
    ((ANGER.key,), ()),
    ((), (ANGER.key, BACKFLIP.key)),
])
def test_event_rejects_immediate_rewards_when_deck_counts_cannot_supply_them(normal, rare):
    run = new_run(
        (), {}, player_hp=10, normal_reward_deck=normal, rare_reward_deck=rare,
        reward_card_catalog={ANGER.key: ANGER, BACKFLIP.key: BACKFLIP})
    state = start_event(enter_room(run, RoomKind.EVENT), EVENT)

    assert available_event_options(state) == ()
    with pytest.raises(ValueError, match="not enough cards for random normal rewards"):
        choose_event_option(state, "take")


def test_event_availability_does_not_reveal_the_position_of_a_ticket():
    ticket = golden_ticket_key(BoardGameClass.IRONCLAD)
    for normal in ((ticket, ANGER.key, BACKFLIP.key), (ANGER.key, BACKFLIP.key, ticket)):
        run = new_run(
            (), {}, player_hp=10, normal_reward_deck=normal,
            reward_card_catalog={ANGER.key: ANGER, BACKFLIP.key: BACKFLIP})
        state = start_event(enter_room(run, RoomKind.EVENT), EVENT)

        assert available_event_options(state) == ("take",)


def test_gain_rejects_zero_count_and_enemy_target():
    with pytest.raises(ValueError, match="random normal card gain"):
        Effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 0, Target.SELF)
    with pytest.raises(ValueError, match="random normal card gain"):
        Effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 1, Target.ENEMY)
