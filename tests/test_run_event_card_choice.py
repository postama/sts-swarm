"""Event card previews keep physical draws separate from the claimed copy."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           claim_event_card_choice, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ANGER, BACKFLIP,
                                                     DEFEND_RED, STRIKE_RED)


OFFER = Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 5, Target.SELF)
EVENT = EventDefinition("choice", (EventOptionDefinition("read", (OFFER,)),))


def test_event_previews_five_draws_deduplicates_and_claims_one_copy():
    deck = (ANGER.key, ANGER.key, BACKFLIP.key, DEFEND_RED.key,
            STRIKE_RED.key)
    cards = {card.key: card for card in
             (ANGER, BACKFLIP, DEFEND_RED, STRIKE_RED)}
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, normal_reward_deck=deck,
        reward_card_catalog=cards), RoomKind.EVENT), EVENT)
    preview = choose_event_option(started, "read")
    assert preview.pending_event_card_options == (
        ANGER.key, BACKFLIP.key, DEFEND_RED.key, STRIKE_RED.key)
    assert preview.normal_reward_deck == deck
    assert preview.deck == ()
    with pytest.raises(ValueError, match="event card choice"):
        enter_room(preview, RoomKind.COMBAT)
    claimed = claim_event_card_choice(preview, 0)
    assert claimed.deck == (ANGER.key,)
    assert claimed.normal_reward_deck == deck[1:]
    assert claimed.pending_event_card_options == ()


def test_event_choice_encodes_preview_source_and_deck_destination():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_CHOICE
               and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_CHOICE
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    renamed = EventDefinition("other", (EventOptionDefinition("other", (OFFER,)),))
    assert mechanic_tokens(renamed) == tokens


def test_event_choice_validates_count_and_target():
    with pytest.raises(ValueError, match="normal card choice"):
        Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 0, Target.SELF)
    with pytest.raises(ValueError, match="normal card choice"):
        Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 5, Target.ENEMY)
