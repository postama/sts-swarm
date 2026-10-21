"""Rulebook v2.30 p21: Transformed replaces ordinary Card Reward icons."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, RunMode,
                           Target, claim_transform_reward, choose_event_option,
                           enter_room, equip_relic, finish_neow_daily_blessing,
                           new_run, skip_transform_reward,
                           start_event, start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import (CARDS, CLEAVE, DEFEND_RED,
                                                    INJURY, STRIKE_RED)
from spire_rl.game.content.board_game.relics import ORRERY
from spire_rl.game.daily_modifiers import TRANSFORMED


def _daily_run(deck=(STRIKE_RED.key, INJURY.key)):
    state = new_run(deck, CARDS, player_hp=5, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.TRANSFORMED}),
                    normal_reward_deck=(CLEAVE.key, DEFEND_RED.key),
                    reward_card_catalog=CARDS)
    return finish_neow_daily_blessing(start_neow_daily_blessing(state))


def test_orrery_card_reward_icons_become_four_skippable_transforms():
    offered = equip_relic(_daily_run(), ORRERY)
    assert offered.pending_transform_rewards == 4
    assert offered.pending_normal_card_packs == 0
    assert offered.normal_reward_deck == (CLEAVE.key, DEFEND_RED.key)
    with pytest.raises(ValueError, match="Transform rewards"):
        enter_room(offered, RoomKind.COMBAT)
    with pytest.raises(ValueError, match="transformable"):
        claim_transform_reward(offered, 1)
    claimed = claim_transform_reward(offered, 0)
    assert claimed.deck == (INJURY.key, CLEAVE.key)
    assert claimed.normal_reward_deck == (DEFEND_RED.key,)
    assert claimed.pending_transform_rewards == 3
    skipped = claimed
    for _ in range(3):
        skipped = skip_transform_reward(skipped)
    assert skipped.pending_transform_rewards == 0
    assert enter_room(skipped, RoomKind.COMBAT).current_room == RoomKind.COMBAT


def test_event_card_reward_icon_transforms_without_revealing_a_pack():
    event = EventDefinition("card icon event", (EventOptionDefinition(
        "take", (Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1, Target.SELF),)),))
    offered = choose_event_option(start_event(enter_room(_daily_run(), RoomKind.EVENT),
                                              event), "take")
    assert offered.pending_transform_rewards == 1
    assert offered.pending_normal_card_options == ()
    assert offered.normal_reward_deck == (CLEAVE.key, DEFEND_RED.key)
    claimed = claim_transform_reward(offered, 0)
    assert claimed.deck == (INJURY.key, CLEAVE.key)


def test_transformed_definition_encodes_replacement_and_physical_pool():
    tokens = mechanic_tokens(TRANSFORMED)
    replaced = next(token for token in tokens
                    if token.kind == 287)
    transform = next(token for token in tokens
                     if token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
                     and token.resource == Resource.MASTER_DECK_CARDS)
    assert replaced.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
    assert replaced.resource == Resource.NORMAL_REWARD_CARDS
    assert tokens.index(replaced) < tokens.index(transform)
    assert transform.amount == math.log1p(1)
    assert any(token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
               and token.resource == Resource.NORMAL_REWARD_CARDS for token in tokens)
    assert SemanticEntityEncoder()(TRANSFORMED).shape == (64,)


def test_transform_reward_requires_pending_offer_and_can_be_skipped_with_only_curses():
    daily = _daily_run((INJURY.key,))
    with pytest.raises(ValueError, match="no Transform reward"):
        skip_transform_reward(daily)
    offered = equip_relic(daily, ORRERY)
    with pytest.raises(ValueError, match="transform"):
        claim_transform_reward(offered, 0)
    skipped = offered
    for _ in range(4):
        skipped = skip_transform_reward(skipped)
    assert skipped.deck == (INJURY.key,)
