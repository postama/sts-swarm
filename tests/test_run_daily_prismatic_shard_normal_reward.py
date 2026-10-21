"""Rulebook v2.30 p21: each Prismatic card preview uses a chosen deck."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, CardRewardSource, DailyModifier,
                           Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, RunMode,
                           Target, claim_normal_card_choice,
                           choose_event_option, enter_room,
                           finish_neow_daily_blessing, new_run,
                           open_normal_card_pack, skip_normal_card_pack,
                           start_event, start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import (ADRENALINE, ANGER,
                                                     BACKFLIP, BLADE_DANCE,
                                                     BLIND, STRIKE_RED)
from spire_rl.game.daily_modifiers import PRISMATIC_SHARD
from spire_rl.game.normal_reward_deck import golden_ticket_key


_EVENT = EventDefinition("card reward", (EventOptionDefinition("take", (
    Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1, Target.SELF),)),))
_SOURCES = (BoardGameClass.IRONCLAD, BoardGameClass.SILENT, None)


def _offer(*, foreign=(BACKFLIP.key, BACKFLIP.key, BLADE_DANCE.key)):
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.IRONCLAD,
                    run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.PRISMATIC_SHARD}),
                    normal_reward_deck=(ANGER.key, STRIKE_RED.key),
                    other_normal_reward_decks={BoardGameClass.SILENT: foreign},
                    other_rare_reward_decks={BoardGameClass.SILENT: (ADRENALINE.key,)},
                    colorless_reward_deck=(BLIND.key,),
                    reward_card_catalog={card.key: card for card in (
                        ADRENALINE, ANGER, BACKFLIP, BLADE_DANCE, BLIND,
                        STRIKE_RED)})
    started = finish_neow_daily_blessing(start_neow_daily_blessing(state))
    return choose_event_option(start_event(
        enter_room(started, RoomKind.EVENT), _EVENT), "take")


def test_mixed_normal_reward_rotates_three_distinct_physical_decks():
    state = _offer()
    shown = open_normal_card_pack(state, _SOURCES)
    assert shown.pending_normal_card_options == (
        ANGER.key, BACKFLIP.key, BLIND.key)
    assert shown.pending_normal_card_sources == (
        CardRewardSource(BoardGameClass.IRONCLAD),
        CardRewardSource(BoardGameClass.SILENT), CardRewardSource(None))
    assert shown.normal_reward_deck == (STRIKE_RED.key, ANGER.key)
    assert shown.other_normal_reward_decks[BoardGameClass.SILENT] == (
        BACKFLIP.key, BLADE_DANCE.key, BACKFLIP.key)
    claimed = claim_normal_card_choice(shown, 1)
    assert claimed.deck == (BACKFLIP.key,)
    assert claimed.other_normal_reward_decks[BoardGameClass.SILENT] == (
        BLADE_DANCE.key,)
    assert claimed.normal_reward_deck == (STRIKE_RED.key, ANGER.key)
    assert claimed.colorless_reward_deck == (BLIND.key,)
    assert claimed.pending_normal_card_sources == ()


def test_colorless_claim_removes_only_colorless_copy_and_skip_preserves_all():
    shown = open_normal_card_pack(_offer(), _SOURCES)
    claimed = claim_normal_card_choice(shown, 2)
    assert claimed.deck == (BLIND.key,)
    assert claimed.colorless_reward_deck == ()
    assert claimed.other_normal_reward_decks[BoardGameClass.SILENT] == (
        BACKFLIP.key, BLADE_DANCE.key, BACKFLIP.key)
    skipped = skip_normal_card_pack(shown)
    assert skipped.deck == ()
    assert skipped.colorless_reward_deck == (BLIND.key,)
    assert skipped.pending_normal_card_sources == ()
    assert skipped.pending_normal_card_packs == 0


def test_foreign_golden_ticket_claim_consumes_its_rare_card():
    ticket = golden_ticket_key(BoardGameClass.SILENT)
    shown = open_normal_card_pack(_offer(foreign=(ticket, BACKFLIP.key)),
                                  _SOURCES)
    assert shown.pending_normal_card_options[1] == ADRENALINE.key
    assert shown.pending_normal_card_sources[1] == CardRewardSource(
        BoardGameClass.SILENT, rare=True)
    claimed = claim_normal_card_choice(shown, 1)
    assert claimed.deck == (ADRENALINE.key,)
    assert claimed.other_normal_reward_decks[BoardGameClass.SILENT] == (
        BACKFLIP.key, ticket)
    assert claimed.other_rare_reward_decks[BoardGameClass.SILENT] == ()


def test_mixed_reward_requires_three_distinct_available_decks():
    state = _offer()
    with pytest.raises(ValueError, match="three distinct"):
        open_normal_card_pack(state)
    with pytest.raises(ValueError, match="three distinct"):
        open_normal_card_pack(state, (BoardGameClass.IRONCLAD,) * 3)
    with pytest.raises(ValueError, match="unavailable"):
        open_normal_card_pack(state, (BoardGameClass.IRONCLAD,
                                      BoardGameClass.WATCHER, None))


def test_modifier_and_option_sources_encode_pool_relationships():
    tokens = mechanic_tokens(PRISMATIC_SHARD)
    assert any(token.kind == 291
               and token.resource == Resource.NORMAL_REWARD_CARDS
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 291
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               for token in tokens)
    assert any(token.kind == 292
               and token.resource == Resource.RARE_REWARD_CARDS
               for token in tokens)
    rare = CardRewardSource(BoardGameClass.SILENT, rare=True)
    origin = mechanic_tokens(rare)[1]
    assert origin.resource == Resource.RARE_REWARD_CARDS
    assert origin.reward_character == BoardGameClass.SILENT
    assert mechanic_tokens(CardRewardSource(None))[1].resource == (
        Resource.COLORLESS_REWARD_CARDS)
    assert SemanticEntityEncoder()(rare).shape == (64,)
