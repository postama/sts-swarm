"""BGNeowQuickStart's boss chest offers one relic per physical round."""

from dataclasses import replace
import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Resource, RoomKind, RunRegion, claim_boss_relic_choice,
                           claim_relic_reward, enter_room, new_run,
                           next_neow_quick_start_boss_relic_round,
                           skip_neow_quick_start_boss_relic_round,
                           start_neow_quick_start_boss_relics)
from spire_rl.game.content.board_game.relics import (ANCHOR, BLOOD_VIAL,
                                                       BLUE_CANDLE,
                                                       CALLING_BELL,
                                                       COFFEE_DRIPPER,
                                                       EMPTY_CAGE, ENCHIRIDION, SOZU,
                                                       WHITE_BEAST)
from spire_rl.game.neow import NEOW_QUICK_START_BOSS_CHESTS


BOSS_RELICS = (WHITE_BEAST, SOZU, EMPTY_CAGE, COFFEE_DRIPPER,
               CALLING_BELL, ENCHIRIDION)


@pytest.mark.parametrize("target,rounds", ((RunRegion.CITY, 1),
                                         (RunRegion.BEYOND, 2),
                                         (RunRegion.ENDING, 2)))
def test_boss_chest_definition_exposes_physical_three_way_choice(target, rounds):
    chest = NEOW_QUICK_START_BOSS_CHESTS[target]
    assert chest.rounds == rounds
    assert chest.options_per_round == 3
    assert chest.claims_per_round == 1
    assert chest.can_skip
    tokens = mechanic_tokens(chest)
    assert any(token.kind == 275
               and token.resource == Resource.BOSS_RELIC_REWARD_DECK
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 276 and token.resource == Resource.OWNED_RELICS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 278 and token.amount == math.log1p(rounds)
               for token in tokens)
    assert any(token.kind == 279 for token in tokens)
    assert SemanticEntityEncoder()(chest).shape == (64,)


def _neow_stage(target=RunRegion.CITY, *, boss_relics=BOSS_RELICS):
    state = new_run((), {}, player_hp=10,
                    boss_relic_deck=tuple(relic.key for relic in boss_relics),
                    relic_deck=(ANCHOR.key, BLOOD_VIAL.key,
                                BLUE_CANDLE.key),
                    relic_catalog={relic.key: relic for relic in
                                   (*boss_relics, ANCHOR, BLOOD_VIAL,
                                    BLUE_CANDLE)})
    return replace(state, neow_blessing_offered=True,
                   neow_quick_start_target=target,
                   neow_quick_start_transform_resolved=True,
                   neow_die_started=True,
                   neow_quick_start_potion_offered=True,
                   neow_quick_start_relics_started=True,
                   neow_quick_start_rare_started=True)


@pytest.mark.parametrize("target,rounds", ((RunRegion.CITY, 1),
                                          (RunRegion.BEYOND, 2),
                                          (RunRegion.ENDING, 2)))
def test_quick_start_act_sets_physical_boss_relic_rounds(target, rounds):
    state = _neow_stage(target)
    first = start_neow_quick_start_boss_relics(state, target)
    assert first.pending_boss_relic_options == (
        WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key)
    assert first.neow_boss_relic_rounds_remaining == rounds
    assert first.boss_relic_deck == tuple(relic.key for relic in BOSS_RELICS[3:]) + (
        WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key)
    assert state.pending_boss_relic_options == ()
    assert SemanticEntityEncoder()(
        tuple(first.relic_catalog[key] for key in first.pending_boss_relic_options)
    ).shape == (3, 64)
    assert all(mechanic_tokens(first.relic_catalog[key])
               for key in first.pending_boss_relic_options)


def test_two_quick_start_rounds_allow_skip_then_claim_and_keep_unpicked_relics():
    first = start_neow_quick_start_boss_relics(
        _neow_stage(RunRegion.BEYOND), RunRegion.BEYOND)
    skipped = skip_neow_quick_start_boss_relic_round(first)
    assert skipped.relics == ()
    assert skipped.neow_boss_relic_rounds_remaining == 1
    with pytest.raises(ValueError, match="finish Neow quick start through its merchant"):
        enter_room(skipped, RoomKind.COMBAT)
    second = next_neow_quick_start_boss_relic_round(skipped)
    assert second.pending_boss_relic_options == (
        COFFEE_DRIPPER.key, CALLING_BELL.key, ENCHIRIDION.key)
    claimed = claim_boss_relic_choice(second, 0)
    assert claimed.relics == (COFFEE_DRIPPER,)
    assert claimed.neow_boss_relic_rounds_remaining == 0
    assert claimed.pending_boss_relic_options == ()
    assert WHITE_BEAST.key in claimed.boss_relic_deck
    with pytest.raises(ValueError, match="finish Neow quick start through its merchant"):
        enter_room(claimed, RoomKind.COMBAT)


def test_first_relic_effects_must_resolve_before_next_neow_round():
    state = _neow_stage(RunRegion.BEYOND,
                        boss_relics=(CALLING_BELL, SOZU, EMPTY_CAGE,
                                     COFFEE_DRIPPER, WHITE_BEAST))
    first = start_neow_quick_start_boss_relics(state, RunRegion.BEYOND)
    bell = claim_boss_relic_choice(first, 0)
    assert bell.neow_boss_relic_rounds_remaining == 1
    assert bell.pending_relic_rewards
    with pytest.raises(ValueError, match="previous Neow relic reward"):
        next_neow_quick_start_boss_relic_round(bell)
    for _ in range(len(bell.pending_relic_rewards)):
        bell = claim_relic_reward(bell, 0)
    second = next_neow_quick_start_boss_relic_round(bell)
    assert second.pending_boss_relic_options
    assert second.boss_relic_deck != first.boss_relic_deck


def test_quick_start_chest_rejects_invalid_stage_and_extra_rounds():
    state = _neow_stage()
    with pytest.raises(ValueError, match="selected quick-start Act"):
        start_neow_quick_start_boss_relics(
            replace(state, neow_quick_start_target=None), RunRegion.CITY)
    with pytest.raises(ValueError, match="completed starting blessing"):
        start_neow_quick_start_boss_relics(
            replace(state, neow_blessing_offered=False), RunRegion.CITY)
    with pytest.raises(ValueError, match="Act II, III, or IV"):
        start_neow_quick_start_boss_relics(state, RunRegion.EXORDIUM)
    one = start_neow_quick_start_boss_relics(state, RunRegion.CITY)
    done = skip_neow_quick_start_boss_relic_round(one)
    with pytest.raises(ValueError, match="completed starting blessing"):
        start_neow_quick_start_boss_relics(done, RunRegion.CITY)
    with pytest.raises(ValueError, match="no Neow boss relic round"):
        next_neow_quick_start_boss_relic_round(done)
    with pytest.raises(ValueError, match="no Neow boss relic choice"):
        skip_neow_quick_start_boss_relic_round(done)
