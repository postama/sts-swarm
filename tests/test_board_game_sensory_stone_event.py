"""Sensory Stone offers one or two colorless rewards at its source HP cost."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           claim_colorless_card_choice, choose_event_option,
                           enter_room, new_run, open_colorless_card_pack,
                           start_event)
from spire_rl.game.content.board_game.cards import BLIND, FINESSE, TRIP
from spire_rl.game.content.board_game.events import EVENTS, SENSORY_STONE


def _started(*, block=0):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, player_block=block,
        colorless_reward_deck=(BLIND.key, FINESSE.key, TRIP.key),
        reward_card_catalog={card.key: card for card in (BLIND, FINESSE, TRIP)}),
        RoomKind.EVENT), SENSORY_STONE)


def test_one_memory_offers_one_colorless_pack_without_hp_cost():
    offered = choose_event_option(_started(), "one_memory")
    assert offered.player_hp == 10 and offered.pending_colorless_card_packs == 1
    claimed = claim_colorless_card_choice(open_colorless_card_pack(offered), 0)
    assert claimed.deck == (BLIND.key,)
    assert claimed.pending_colorless_card_packs == 0


def test_two_memories_costs_two_hp_through_block_and_queues_two_packs():
    offered = choose_event_option(_started(block=3), "two_memories")
    assert (offered.player_hp, offered.player_block) == (8, 3)
    assert offered.pending_colorless_card_packs == 2
    first = claim_colorless_card_choice(open_colorless_card_pack(offered), 1)
    second = claim_colorless_card_choice(open_colorless_card_pack(first), 1)
    assert second.deck == (FINESSE.key, TRIP.key)
    assert second.pending_colorless_card_packs == 0


def test_catalog_and_encoder_expose_reward_count_and_hp_cost():
    assert EVENTS[SENSORY_STONE.key] is SENSORY_STONE
    assert [effect.type for effect in SENSORY_STONE.options[1].effects] == [
        EffectType.OFFER_COLORLESS_CARD_PACKS, EffectType.LOSE_HP,
    ]
    tokens = mechanic_tokens(SENSORY_STONE)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert sum(token.effect_type == EffectType.OFFER_COLORLESS_CARD_PACKS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               for token in tokens) == 2
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.PLAYER_HP for token in tokens)
