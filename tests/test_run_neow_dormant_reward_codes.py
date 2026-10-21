"""Dormant BGNeowReward codes still resolve through the shared run rules."""

import math
from dataclasses import replace

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, Resource,
                           claim_colorless_card_choice,
                           claim_normal_card_choice, choose_neow_blessing,
                           new_run, open_colorless_card_pack,
                           open_normal_card_pack)
from spire_rl.game.content.board_game.cards import BLIND, FINESSE, TRIP
from spire_rl.game.neow import neow_card_options


def test_card_gold_combo_grants_gold_and_one_physical_card_choice():
    option = neow_card_options("-W")[0]
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.IRONCLAD,
                    normal_reward_deck=("BGCleave", "BGAnger", "BGFlex"))
    offered = choose_neow_blessing(replace(
        state, neow_blessing_offered=True,
        neow_blessing_options=(option,)), 0)
    assert offered.gold == 5
    assert offered.pending_normal_card_packs == 1
    opened = open_normal_card_pack(offered)
    claimed = claim_normal_card_choice(opened, 1)
    assert claimed.deck == ("BGAnger",)
    assert claimed.gold == 5
    assert claimed.normal_reward_deck == ("BGCleave", "BGFlex")
    tokens = mechanic_tokens(option)
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.OFFER_NORMAL_CARD_PACKS,
        EffectType.OFFER_NORMAL_CARD_PACKS,
        EffectType.GAIN_GOLD]
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(5) for token in tokens)


def test_two_colorless_choices_use_two_separate_physical_packs():
    option = neow_card_options("-)")[0]
    cards = (BLIND, FINESSE, TRIP)
    state = new_run((), {}, player_hp=10,
                    colorless_reward_deck=tuple(card.key for card in cards),
                    reward_card_catalog={card.key: card for card in cards})
    offered = choose_neow_blessing(replace(
        state, neow_blessing_offered=True,
        neow_blessing_options=(option,)), 0)
    assert offered.pending_colorless_card_packs == 2
    first = open_colorless_card_pack(offered)
    chosen = claim_colorless_card_choice(first, 1)
    second = open_colorless_card_pack(chosen)
    finished = claim_colorless_card_choice(second, 1)
    assert finished.deck == (FINESSE.key, TRIP.key)
    assert finished.colorless_reward_deck == (BLIND.key,)
    assert finished.pending_colorless_card_packs == 0
    assert any(token.effect_type == EffectType.OFFER_COLORLESS_CARD_PACKS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(option))
