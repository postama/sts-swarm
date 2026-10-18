"""We Meet Again gates all three source trades and preserves payment order."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardRarity, EffectType, Resource,
                           RoomKind, available_event_options,
                           claim_event_relic, choose_event_option, enter_room,
                           new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, APPARITION, FEED
from spire_rl.game.content.board_game.events import EVENTS, WE_MEET_AGAIN
from spire_rl.game.content.board_game.relics import (ANCHOR, FUSION_HAMMER,
                                                      OLD_COIN)


def _started(*, cards=(), relics=(), gold=0):
    return start_event(enter_room(new_run(
        tuple(card.key for card in cards),
        {card.key: card for card in cards}, player_hp=10,
        relics=relics, gold=gold, relic_deck=(OLD_COIN.key,),
        relic_catalog={OLD_COIN.key: OLD_COIN}),
        RoomKind.EVENT), WE_MEET_AGAIN)


def test_gold_trade_costs_four_before_random_relic_is_equipped():
    state = _started(gold=4)
    assert available_event_options(state) == ("give_gold", "leave")
    pending = choose_event_option(state, "give_gold")
    assert pending.gold == 0 and pending.relics == ()
    assert pending.pending_event_relic_key == OLD_COIN.key
    claimed = claim_event_relic(pending)
    assert claimed.relics == (OLD_COIN,)
    assert claimed.gold == 10


def test_relic_trade_requires_chosen_payable_relic_before_reward():
    state = _started(relics=(FUSION_HAMMER, ANCHOR))
    assert available_event_options(state) == ("give_relic", "leave")
    with pytest.raises(ValueError, match="relic payment choice"):
        choose_event_option(state, "give_relic")
    pending = choose_event_option(state, "give_relic", pay_relic_index=1)
    assert pending.relics == (FUSION_HAMMER,)
    assert claim_event_relic(pending).relics == (FUSION_HAMMER, OLD_COIN)


def test_card_trade_accepts_only_purgeable_uncommon_or_rare():
    state = _started(cards=(ANGER, APPARITION, FEED))
    assert available_event_options(state) == ("give_card", "leave")
    with pytest.raises(ValueError, match="distinct purgeable"):
        choose_event_option(state, "give_card", remove_card_indices=(0,))
    pending = choose_event_option(state, "give_card", remove_card_indices=(2,))
    assert pending.deck == (ANGER.key, APPARITION.key)
    assert pending.pending_event_relic_key == OLD_COIN.key
    claimed = claim_event_relic(pending)
    assert claimed.relics == (OLD_COIN,)
    fixed = CardDefinition("fixed", 0, (), rarity=CardRarity.RARE,
                           purgeable=False)
    assert available_event_options(_started(cards=(ANGER, fixed))) == ("leave",)


def test_leave_and_encoder_expose_guarded_trade_mechanics():
    empty = _started()
    assert available_event_options(empty) == ("leave",)
    assert choose_event_option(empty, "leave").relics == ()
    assert EVENTS[WE_MEET_AGAIN.key] is WE_MEET_AGAIN
    tokens = mechanic_tokens(WE_MEET_AGAIN)
    assert sum(token.kind == 190 for token in tokens) == 4
    assert any(token.kind == 210 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.PAY_CHOSEN_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert {(token.resource, token.card_rarity) for token in tokens
            if token.kind == 209} == {
                (Resource.MASTER_DECK_CARDS, CardRarity.UNCOMMON),
                (Resource.MASTER_DECK_CARDS, CardRarity.RARE),
            }
