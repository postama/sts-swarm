"""Neow's quick start begins with Gold and physical card choices."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, RunRegion,
                           claim_normal_card_choice, new_run,
                           open_normal_card_pack, skip_normal_card_pack,
                           start_neow_quick_start_opening,
                           start_neow_quick_start_boss_relics)
from spire_rl.game.content.board_game.relics import (EMPTY_CAGE, SOZU,
                                                       WHITE_BEAST)
from spire_rl.game.neow import NEOW_QUICK_START_OPENINGS


def _ready():
    run = new_run((), {}, player_hp=10, gold=2,
                  character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy",
                                      "BGDeflect", "BGAccuracy"),
                  rare_reward_deck=("BGDoppelganger", "BGAdrenaline",
                                    "BGStormOfSteel"),
                  boss_relic_deck=(WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key),
                  relic_catalog={relic.key: relic for relic in
                                 (WHITE_BEAST, SOZU, EMPTY_CAGE)})
    return replace(run, neow_blessing_offered=True)


@pytest.mark.parametrize("target,gold,packs", ((RunRegion.CITY, 6, 4),
                                               (RunRegion.BEYOND, 7, 4),
                                               (RunRegion.ENDING, 10, 5)))
def test_quick_start_opening_uses_source_gold_and_card_counts(target, gold, packs):
    state = _ready()
    opened = start_neow_quick_start_opening(state, target)
    assert opened.gold == state.gold + gold
    assert opened.neow_quick_start_target == target
    assert opened.pending_normal_card_packs == packs
    assert opened.pending_normal_card_options == ()
    assert opened.normal_reward_deck == state.normal_reward_deck
    first = open_normal_card_pack(opened)
    assert first.pending_normal_card_options == (
        "BGDeflect", "BGAccuracy", "BGDeflect")
    claimed = claim_normal_card_choice(first, 0)
    assert claimed.deck == ("BGDeflect",)
    assert claimed.pending_normal_card_packs == packs - 1
    assert state.gold == 2 and state.deck == ()


def test_selected_act_is_reused_by_later_boss_chest_stage():
    opened = start_neow_quick_start_opening(_ready(), RunRegion.CITY)
    with pytest.raises(ValueError, match="existing rewards"):
        start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    while opened.pending_normal_card_packs:
        opened = skip_normal_card_pack(opened)
    with pytest.raises(ValueError, match="selected quick-start Act"):
        start_neow_quick_start_boss_relics(opened, RunRegion.BEYOND)
    chest = start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    assert chest.neow_boss_relic_rounds_remaining == 1
    with pytest.raises(ValueError, match="completed blessing"):
        start_neow_quick_start_opening(opened, RunRegion.CITY)


def test_quick_start_opening_encoder_preserves_resources_and_quantities():
    opening = NEOW_QUICK_START_OPENINGS[RunRegion.ENDING]
    tokens = mechanic_tokens(opening)
    effect_tokens = [token for token in tokens if token.effect_type]
    assert [token.effect_type for token in effect_tokens] == [
        EffectType.GAIN_GOLD, EffectType.OFFER_NORMAL_CARD_PACKS]
    assert [token.amount for token in effect_tokens] == [
        math.log1p(10), math.log1p(5)]
    assert any(token.amount == math.log1p(int(RunRegion.ENDING))
               for token in tokens if token.kind == 234)
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_OPENINGS.values())).shape == (3, 64)


def test_quick_start_opening_requires_finished_neow_and_valid_target():
    state = _ready()
    with pytest.raises(ValueError, match="completed blessing"):
        start_neow_quick_start_opening(
            replace(state, neow_blessing_offered=False), RunRegion.CITY)
    with pytest.raises(ValueError, match="Act II, III, or IV"):
        start_neow_quick_start_opening(state, RunRegion.EXORDIUM)
