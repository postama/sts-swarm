"""Neow's quick start begins with Gold and physical card choices."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, CardKind, Effect, EffectType, Resource,
                           RunRegion, Target,
                           claim_normal_card_choice, new_run,
                           open_normal_card_pack, skip_normal_card_pack,
                           resolve_neow_quick_start_transform,
                           start_neow_quick_start_die,
                           resolve_neow_quick_start_die,
                           offer_neow_quick_start_potion,
                           skip_potion_reward,
                           start_neow_quick_start_relics,
                           next_neow_quick_start_relic,
                           claim_event_relic,
                           start_neow_quick_start_rare_cards,
                           skip_neow_quick_start_rare_card_choice,
                           start_neow_quick_start_opening,
                           start_neow_quick_start_boss_relics)
from spire_rl.game import (skip_neow_quick_start_boss_relic_round,
                           start_neow_quick_start_later_cards)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import (ANCHOR, BLOOD_VIAL,
                                                       EMPTY_CAGE, SOZU,
                                                       WHITE_BEAST)
from spire_rl.game.neow import (NEOW_QUICK_START_OPENINGS,
                                NEOW_QUICK_START_TRANSFORM)
from spire_rl.game.run import _transform_chosen_deck_cards


def _ready():
    run = new_run((), {}, player_hp=10, gold=2,
                  character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy",
                                      "BGDeflect", "BGAccuracy"),
                  rare_reward_deck=("BGDoppelganger", "BGAdrenaline",
                                    "BGStormOfSteel"),
                  boss_relic_deck=(WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key),
                  relic_deck=(ANCHOR.key, BLOOD_VIAL.key),
                  relic_catalog={relic.key: relic for relic in
                                 (WHITE_BEAST, SOZU, EMPTY_CAGE,
                                  ANCHOR, BLOOD_VIAL)})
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
    with pytest.raises(ValueError, match="quick-start transform"):
        start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    opened = resolve_neow_quick_start_transform(opened)
    with pytest.raises(ValueError, match="quick-start die"):
        start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    opened = start_neow_quick_start_die(opened)
    opened = resolve_neow_quick_start_die(replace(opened, neow_die_face=6))
    with pytest.raises(ValueError, match="quick-start potion"):
        start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    opened = offer_neow_quick_start_potion(opened)
    opened = skip_potion_reward(opened, 0)
    with pytest.raises(ValueError, match="quick-start relics"):
        start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    opened = start_neow_quick_start_relics(opened)
    opened = claim_event_relic(opened)
    opened = next_neow_quick_start_relic(opened)
    opened = claim_event_relic(opened)
    with pytest.raises(ValueError, match="quick-start rare cards"):
        start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    opened = start_neow_quick_start_rare_cards(opened)
    opened = skip_neow_quick_start_rare_card_choice(opened)
    with pytest.raises(ValueError, match="selected quick-start Act"):
        start_neow_quick_start_boss_relics(opened, RunRegion.BEYOND)
    chest = start_neow_quick_start_boss_relics(opened, RunRegion.CITY)
    assert chest.neow_boss_relic_rounds_remaining == 1
    with pytest.raises(ValueError, match="completed boss chest"):
        start_neow_quick_start_later_cards(chest)
    after_chest = start_neow_quick_start_later_cards(
        skip_neow_quick_start_boss_relic_round(chest))
    assert after_chest.neow_quick_start_later_cards_started
    assert after_chest.pending_normal_card_packs == 0
    with pytest.raises(ValueError, match="completed blessing"):
        start_neow_quick_start_opening(opened, RunRegion.CITY)


def test_quick_start_opening_encoder_preserves_resources_and_quantities():
    opening = NEOW_QUICK_START_OPENINGS[RunRegion.ENDING]
    tokens = mechanic_tokens(opening)
    effect_tokens = [token for token in tokens if token.effect_type
                     and token.resource != Resource.MASTER_DECK_CARDS]
    assert [token.effect_type for token in effect_tokens] == [
        EffectType.GAIN_GOLD, EffectType.OFFER_NORMAL_CARD_PACKS]
    assert [token.amount for token in effect_tokens] == [
        math.log1p(10), math.log1p(5)]
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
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


def test_quick_start_transform_can_choose_a_purgeable_curse():
    opened = start_neow_quick_start_opening(_ready(), RunRegion.CITY)
    while opened.pending_normal_card_packs:
        opened = skip_normal_card_pack(opened)
    injury = CARDS["BGInjury"]
    with_curse = replace(opened, deck=(injury.key,), cards={injury.key: injury})
    with pytest.raises(ValueError, match="quick-start card rewards"):
        resolve_neow_quick_start_transform(
            replace(with_curse, pending_normal_card_packs=1), 0)
    with pytest.raises(ValueError, match="all remaining transformable"):
        _transform_chosen_deck_cards(with_curse, 1, (0,))
    transformed = resolve_neow_quick_start_transform(with_curse, 0)
    assert transformed.deck == ("BGDeflect",)
    assert transformed.normal_reward_deck.count("BGDeflect") == 1
    assert transformed.neow_quick_start_transform_resolved
    assert with_curse.deck == (injury.key,)
    with pytest.raises(ValueError, match="requires the card rewards"):
        resolve_neow_quick_start_transform(transformed, 0)
    bane = CARDS["BGAscendersBane"]
    with_bane = replace(opened, deck=(bane.key,), cards={bane.key: bane})
    with pytest.raises(ValueError, match="all remaining transformable"):
        resolve_neow_quick_start_transform(with_bane, 0)


def test_quick_start_transform_skip_and_model_eligibility():
    opened = start_neow_quick_start_opening(_ready(), RunRegion.BEYOND)
    while opened.pending_normal_card_packs:
        opened = skip_normal_card_pack(opened)
    skipped = resolve_neow_quick_start_transform(opened)
    assert skipped.deck == opened.deck
    assert skipped.neow_quick_start_transform_resolved
    assert NEOW_QUICK_START_TRANSFORM.effect.include_purgeable_curses
    tokens = mechanic_tokens(NEOW_QUICK_START_TRANSFORM)
    assert any(token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.kind == 235 and token.card_kind == CardKind.CURSE
               for token in tokens)
    assert any(token.kind == 237 for token in tokens)
    assert SemanticEntityEncoder()(NEOW_QUICK_START_TRANSFORM).shape == (64,)
    with pytest.raises(ValueError, match="Curse inclusion"):
        Effect(EffectType.GAIN_GOLD, 1, Target.SELF,
               include_purgeable_curses=True)
