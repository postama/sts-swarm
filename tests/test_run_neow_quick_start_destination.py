"""Source quick-start merchant exits directly to the selected Act."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, BoardGameClass, Resource, RoomKind,
                           RunRegion, enter_neow_quick_start_merchant,
                           enter_room, leave_neow_quick_start_merchant, new_run)
from spire_rl.game import (claim_event_relic, next_neow_quick_start_boss_relic_round,
                           next_neow_quick_start_rare_card_round,
                           next_neow_quick_start_relic, offer_neow_quick_start_potion,
                           resolve_neow_quick_start_die,
                           resolve_neow_quick_start_removal,
                           resolve_neow_quick_start_transform,
                           resolve_neow_quick_start_upgrades,
                           skip_neow_quick_start_boss_relic_round,
                           skip_neow_quick_start_rare_card_choice,
                           skip_normal_card_pack, skip_potion_reward,
                           start_neow_quick_start_boss_relics,
                           start_neow_quick_start_die,
                           start_neow_quick_start_later_cards,
                           start_neow_quick_start_opening,
                           start_neow_quick_start_rare_cards,
                           start_neow_quick_start_relics)
from spire_rl.game.content.board_game.relics import (AKABEKO, ANCHOR,
                                                       BLOOD_VIAL, BLUE_CANDLE,
                                                       CALIPERS, GREMLIN_HORN,
                                                       HAPPY_FLOWER, LANTERN,
                                                       VAJRA)
from spire_rl.game.encounter_deck import shuffled_encounter_decks
from spire_rl.game.neow import NEOW_QUICK_START_DESTINATIONS
from spire_rl.game.rng import RNG


def _merchant(target):
    state = new_run((), {}, player_hp=10, gold=40,
                    character=BoardGameClass.SILENT, encounter_seed=57)
    state = replace(state, neow_blessing_offered=True,
                    neow_quick_start_target=target,
                    neow_quick_start_upgrades_resolved=True)
    return enter_neow_quick_start_merchant(state)


@pytest.mark.parametrize("target", (RunRegion.CITY, RunRegion.BEYOND,
                                    RunRegion.ENDING))
def test_merchant_exit_jumps_to_selected_act_and_refreshes_encounters(target):
    merchant = _merchant(target)
    rng = RNG(merchant.encounter_rng_state)
    expected_normal, expected_elite = shuffled_encounter_decks(
        target, merchant.ascension, rng)
    entered = leave_neow_quick_start_merchant(merchant)
    assert entered.neow_quick_start_completed
    assert entered.region == target
    assert entered.floor_number == 1
    assert entered.current_room == (RoomKind.CAMPFIRE if target == RunRegion.ENDING
                                   else None)
    assert not entered.shop_open and entered.shop_cards == ()
    assert entered.normal_encounter_deck == expected_normal
    assert entered.elite_encounter_deck == expected_elite
    assert entered.encounter_rng_state == rng.state
    assert entered.gold == merchant.gold
    assert entered.act_keys == (frozenset(ActKey) if target == RunRegion.ENDING
                                else frozenset())
    assert enter_room(entered, RoomKind.COMBAT).current_room == RoomKind.COMBAT
    with pytest.raises(ValueError, match="quick-start merchant"):
        leave_neow_quick_start_merchant(entered)


def test_exit_requires_merchant_and_destination_input_encodes_keys():
    merchant = _merchant(RunRegion.ENDING)
    with pytest.raises(ValueError, match="quick-start merchant"):
        leave_neow_quick_start_merchant(replace(merchant, shop_open=False))
    with pytest.raises(ValueError, match="act keys"):
        new_run((), {}, player_hp=10, act_keys=frozenset({"ruby"}))
    city_tokens = mechanic_tokens(
        NEOW_QUICK_START_DESTINATIONS[RunRegion.CITY])
    ending_tokens = mechanic_tokens(
        NEOW_QUICK_START_DESTINATIONS[RunRegion.ENDING])
    assert not any(token.act_key for token in city_tokens)
    assert any(token.kind == 248 and token.resource == Resource.RUN_REGION
               and token.amount == math.log1p(int(RunRegion.ENDING))
               for token in ending_tokens)
    assert {token.act_key for token in ending_tokens if token.kind == 249} == {
        ActKey.RUBY, ActKey.SAPPHIRE, ActKey.EMERALD}
    assert all(token.resource == Resource.ACT_KEYS
               for token in ending_tokens if token.kind == 249)
    assert SemanticEntityEncoder()(
        tuple(NEOW_QUICK_START_DESTINATIONS.values())).shape == (3, 64)


@pytest.mark.parametrize("target", (RunRegion.CITY, RunRegion.BEYOND,
                                    RunRegion.ENDING))
def test_complete_quick_start_sequence_reaches_selected_act(target):
    relics = (ANCHOR, BLOOD_VIAL, BLUE_CANDLE, CALIPERS,
              GREMLIN_HORN, HAPPY_FLOWER, AKABEKO, LANTERN, VAJRA)
    state = new_run((), {}, player_hp=10, gold=5,
                    character=BoardGameClass.SILENT,
                    relic_deck=tuple(relic.key for relic in relics))
    state = start_neow_quick_start_opening(
        replace(state, neow_blessing_offered=True), target)
    while state.pending_normal_card_packs:
        state = skip_normal_card_pack(state)
    state = start_neow_quick_start_die(
        resolve_neow_quick_start_transform(state))
    while state.neow_die_rounds_remaining:
        state = resolve_neow_quick_start_die(replace(state, neow_die_face=6))
    state = skip_potion_reward(offer_neow_quick_start_potion(state), 0)
    state = start_neow_quick_start_relics(state)
    while True:
        state = claim_event_relic(state)
        if not state.neow_quick_start_relics_remaining:
            break
        state = next_neow_quick_start_relic(state)
    state = start_neow_quick_start_rare_cards(state)
    while True:
        state = skip_neow_quick_start_rare_card_choice(state)
        if not state.neow_quick_start_rare_rounds_remaining:
            break
        state = next_neow_quick_start_rare_card_round(state)
    state = start_neow_quick_start_boss_relics(state, target)
    while True:
        state = skip_neow_quick_start_boss_relic_round(state)
        if not state.neow_boss_relic_rounds_remaining:
            break
        state = next_neow_quick_start_boss_relic_round(state)
    state = start_neow_quick_start_later_cards(state)
    while state.pending_normal_card_packs:
        state = skip_normal_card_pack(state)
    state = resolve_neow_quick_start_removal(state, 0)
    state = resolve_neow_quick_start_upgrades(state)
    state = enter_neow_quick_start_merchant(state)
    state = leave_neow_quick_start_merchant(state)
    assert state.region == target and state.neow_quick_start_completed
    assert state.current_room == (RoomKind.CAMPFIRE if target == RunRegion.ENDING
                                  else None)
