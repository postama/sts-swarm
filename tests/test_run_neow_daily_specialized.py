"""Pinned daily Specialized confirms five copies of one random card."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, Effect, EffectType, Resource, RoomKind,
                           RunMode, Target, enter_room,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import CLEAVE
from spire_rl.game.neow import NEOW_DAILY_SPECIALIZED

COLORLESS_FIVE = ("BGBlind", "BGFinesse", "BGTrip", "BGGood Instincts",
                  "BGFlash of Steel")


def test_specialized_displays_five_copies_without_acquiring_or_drawing_deck():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.SPECIALIZED}))
    shown = start_neow_daily_blessing(state, specialized_card_key=CLEAVE.key)
    assert shown.neow_daily_preview_cards == (CLEAVE.key,) * 5
    assert shown.deck == state.deck == ()
    assert shown.normal_reward_deck == state.normal_reward_deck
    assert shown.rare_reward_deck == state.rare_reward_deck
    assert not shown.neow_daily_blessing_resolved
    with pytest.raises(ValueError, match="resolve daily Neow"):
        enter_room(shown, RoomKind.COMBAT)
    finished = finish_neow_daily_blessing(shown)
    assert finished.neow_daily_preview_cards == ()
    assert finished.neow_daily_blessing_resolved


def test_specialized_preview_follows_allstar_card_gain():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.ALLSTAR,
                                               DailyModifier.SPECIALIZED}),
                    colorless_reward_deck=COLORLESS_FIVE)
    shown = start_neow_daily_blessing(state, specialized_card_key=CLEAVE.key)
    assert shown.neow_daily_preview_cards == (CLEAVE.key,) * 5
    assert shown.deck == COLORLESS_FIVE


def test_specialized_requires_explicit_supported_chance_outcome():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.SPECIALIZED}))
    with pytest.raises(ValueError, match="chance outcome"):
        start_neow_daily_blessing(state)
    with pytest.raises(ValueError, match="defined chance outcome"):
        start_neow_daily_blessing(state, specialized_card_key="missing")
    no_modifier = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY)
    with pytest.raises(ValueError, match="requires Specialized"):
        start_neow_daily_blessing(no_modifier, specialized_card_key=CLEAVE.key)
    draft = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.SPECIALIZED,
                                               DailyModifier.DRAFT}))
    with pytest.raises(NotImplementedError, match="modifier behavior"):
        start_neow_daily_blessing(draft, specialized_card_key=CLEAVE.key)


def test_specialized_definition_exposes_single_draw_with_five_copy_reveal():
    tokens = mechanic_tokens(NEOW_DAILY_SPECIALIZED)
    assert any(token.kind == 269 and token.resource == Resource.CARD_LIBRARY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.REVEAL_DUPLICATE_RANDOM_CARD
               and token.resource == Resource.CARD_LIBRARY
               and token.amount == math.log1p(5) for token in tokens)
    assert not any(token.resource == Resource.MASTER_DECK_CARDS
                   for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_SPECIALIZED).shape == (64,)
    with pytest.raises(ValueError, match="duplicate random card reveal"):
        Effect(EffectType.REVEAL_DUPLICATE_RANDOM_CARD, 0, Target.SELF)
