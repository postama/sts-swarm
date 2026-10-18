"""Bonfire Elementals resolves card rarity outcomes in source order."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardRarity, EffectType, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ANGER, APPARITION, FEED,
                                                     INJURY, PARASITE,
                                                     STRIKE_RED)
from spire_rl.game.content.board_game.events import BONFIRE, EVENTS


def _started(*cards, hp=5, block=4):
    return start_event(enter_room(new_run(
        tuple(card.key for card in cards),
        {card.key: card for card in cards},
        player_hp=hp, player_max_hp=10, player_block=block),
        RoomKind.EVENT), BONFIRE)


@pytest.mark.parametrize("card,expected_hp", (
    (STRIKE_RED, 5),
    (ANGER, 5),
    (APPARITION, 8),
    (FEED, 10),
    (INJURY, 4),
    (PARASITE, 2),
))
def test_offer_removes_card_and_resolves_source_rarity_reward(card, expected_hp):
    result = choose_event_option(_started(card), "offer_card")
    assert result.deck == ()
    assert result.player_hp == expected_hp
    assert result.player_block == 4


def test_special_card_has_no_reward_and_unpurgeable_pool_is_noop():
    special = CardDefinition("test special", 0, (), rarity=CardRarity.SPECIAL)
    result = choose_event_option(_started(special), "offer_card")
    assert result.deck == () and result.player_hp == 5
    fixed = CardDefinition("fixed", 0, (), rarity=CardRarity.RARE,
                           purgeable=False)
    state = _started(fixed)
    assert available_event_options(state) == ("offer_card",)
    assert choose_event_option(state, "offer_card").deck == (fixed.key,)


def test_multiple_purgeable_cards_require_a_specific_choice():
    state = _started(ANGER, FEED)
    with pytest.raises(ValueError, match="choose one master-deck card"):
        choose_event_option(state, "offer_card")
    chosen = choose_event_option(state, "offer_card", remove_card_indices=(1,))
    assert chosen.deck == (ANGER.key,)
    assert chosen.player_hp == 10


def test_catalog_and_encoder_show_all_rarity_outcomes_in_order():
    assert EVENTS[BONFIRE.key] is BONFIRE
    assert tuple(option.key for option in BONFIRE.options) == ("offer_card",)
    tokens = mechanic_tokens(BONFIRE)
    effects = [(token.effect_type, token.card_rarity) for token in tokens
               if token.kind == 5 and token.effect_type]
    assert effects == [
        (EffectType.HEAL, CardRarity.UNCOMMON),
        (EffectType.HEAL_TO_MAX_HP, CardRarity.RARE),
        (EffectType.REMOVE_MASTER_DECK_CARDS, 0),
        (EffectType.LOSE_HP, CardRarity.CURSE),
    ]
