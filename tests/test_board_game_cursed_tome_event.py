"""Cursed Tome's three reachable choices use distinct card reward paths."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           choose_event_option, claim_rare_card_choice,
                           claim_normal_card_choice, enter_room, new_run,
                           open_normal_card_pack, skip_rare_card_choice,
                           start_event)
from spire_rl.game.content.board_game.cards import (ANGER, BACKFLIP, FEED,
                                                     OFFERING)
from spire_rl.game.content.board_game.events import CURSED_TOME, EVENTS


def _started():
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, player_block=5,
        curse_deck=("BGInjury",),
        normal_reward_deck=(ANGER.key, BACKFLIP.key, ANGER.key),
        rare_reward_deck=(FEED.key, OFFERING.key, FEED.key),
        reward_card_catalog={card.key: card for card in
                             (ANGER, BACKFLIP, FEED, OFFERING)}),
        RoomKind.EVENT), CURSED_TOME)


def test_curse_choice_obtains_curse_and_offers_three_rare_previews():
    state = choose_event_option(_started(), "curse_and_rare_offer")
    assert state.deck == ("BGInjury",)
    assert state.pending_rare_card_options == (FEED.key, OFFERING.key)
    claimed = claim_rare_card_choice(state, 1)
    assert claimed.deck == ("BGInjury", OFFERING.key)
    assert claimed.rare_reward_deck == (FEED.key, FEED.key)


def test_curse_choice_can_decline_rare_offer_without_consuming_cards():
    offered = choose_event_option(_started(), "curse_and_rare_offer")
    declined = skip_rare_card_choice(offered)
    assert declined.deck == ("BGInjury",)
    assert declined.rare_reward_deck == (FEED.key, OFFERING.key, FEED.key)
    assert declined.pending_rare_card_options == ()


def test_direct_rare_choice_loses_hp_and_obtains_first_rare_card():
    state = choose_event_option(_started(), "rare_card")
    assert state.player_hp == 8 and state.player_block == 5
    assert state.deck == (FEED.key,)
    assert state.rare_reward_deck == (OFFERING.key, FEED.key)
    assert state.pending_rare_card_options == ()


def test_normal_pack_choice_loses_hp_then_offers_a_pack():
    state = choose_event_option(_started(), "normal_pack")
    assert state.player_hp == 9 and state.player_block == 5
    assert state.pending_normal_card_packs == 1
    opened = open_normal_card_pack(state)
    assert opened.pending_normal_card_options
    claimed = claim_normal_card_choice(opened, 0)
    assert len(claimed.deck) == 1
    assert claimed.pending_normal_card_packs == 0


def test_catalog_and_encoder_expose_only_three_reachable_choices():
    assert EVENTS[CURSED_TOME.key] is CURSED_TOME
    assert tuple(option.key for option in CURSED_TOME.options) == (
        "curse_and_rare_offer", "rare_card", "normal_pack")
    tokens = mechanic_tokens(CURSED_TOME)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RARE_CARDS
               and token.resource == Resource.RARE_REWARD_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
               and token.resource == Resource.NORMAL_REWARD_CARDS for token in tokens)
