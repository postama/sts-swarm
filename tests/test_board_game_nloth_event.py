"""N'loth trades a hidden eligible relic or a chosen potion for rare cards."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_rare_card_choice,
                           choose_event_option, enter_room, new_run,
                           skip_rare_card_choice, start_event)
from spire_rl.game.content.board_game.cards import FEED, OFFERING
from spire_rl.game.content.board_game.events import EVENTS, NLOTH
from spire_rl.game.content.board_game.potions import BLOCK_POTION, ENERGY_POTION
from spire_rl.game.content.board_game.relics import ANCHOR, FUSION_HAMMER


def _started(*, relics=(), potions=()):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics, potions=potions,
        rare_reward_deck=(FEED.key, OFFERING.key, FEED.key),
        reward_card_catalog={FEED.key: FEED, OFFERING.key: OFFERING}),
        RoomKind.EVENT), NLOTH)


def test_relic_trade_pays_secret_eligible_relic_then_offers_rare_cards():
    state = _started(relics=(FUSION_HAMMER, ANCHOR))
    assert state.event_revealed_relic_index is None
    assert state.event_hidden_relic_index == 1
    offered = choose_event_option(state, "give_relic")
    assert offered.relics == (FUSION_HAMMER,)
    assert offered.pending_rare_card_options == (FEED.key, OFFERING.key)
    claimed = claim_rare_card_choice(offered, 1)
    assert claimed.deck == (OFFERING.key,)
    assert claimed.rare_reward_deck == (FEED.key, FEED.key)


def test_relic_trade_can_decline_rare_offer_after_relic_is_paid():
    offered = choose_event_option(_started(relics=(ANCHOR,)), "give_relic")
    skipped = skip_rare_card_choice(offered)
    assert skipped.relics == ()
    assert skipped.deck == ()
    assert skipped.rare_reward_deck == (FEED.key, OFFERING.key, FEED.key)
    assert skipped.pending_rare_card_options == ()


def test_potion_trade_destroys_chosen_potion_and_gains_one_rare_card():
    state = _started(potions=(BLOCK_POTION, ENERGY_POTION))
    gained = choose_event_option(state, "give_potion", pay_potion_index=1)
    assert gained.potions == (BLOCK_POTION,)
    assert gained.deck == (FEED.key,)
    assert gained.rare_reward_deck == (OFFERING.key, FEED.key)
    assert gained.pending_rare_card_options == ()


def test_unaffordable_options_and_leave():
    none = _started()
    assert available_event_options(none) == ("leave",)
    assert choose_event_option(none, "leave").deck == ()
    relic_only = _started(relics=(ANCHOR,))
    assert available_event_options(relic_only) == ("give_relic", "leave")
    potion_only = _started(potions=(BLOCK_POTION,))
    assert available_event_options(potion_only) == ("give_potion", "leave")


def test_catalog_encoder_preserves_payment_and_reward_sources():
    assert EVENTS[NLOTH.key] is NLOTH
    assert NLOTH.locks_relic_activation
    tokens = mechanic_tokens(NLOTH)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert not any(token.kind == 206 for token in tokens)
    for effect_type, resource in (
        (EffectType.PAY_RANDOM_RELIC, Resource.OWNED_RELICS),
        (EffectType.PAY_POTION, Resource.OWNED_POTIONS),
        (EffectType.OFFER_RARE_CARD_CHOICE, Resource.RARE_REWARD_CARDS),
        (EffectType.GAIN_RANDOM_RARE_CARDS, Resource.RARE_REWARD_CARDS),
    ):
        assert any(token.effect_type == effect_type and token.resource == resource
                   for token in tokens)
