"""Specialized with Sealed Deck obtains five copies before the grid offer."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, CardRarity, DailyModifier, Effect,
                           EffectType, Resource, RunMode, Target,
                           choose_neow_daily_sealed_cards, claim_event_relic,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import CLEAVE
from spire_rl.game.content.board_game.relics import COFFEE_DRIPPER
from spire_rl.game.neow import NEOW_DAILY_SPECIALIZED_WITH_SEALED

COLORLESS_FIVE = ("BGBlind", "BGFinesse", "BGTrip", "BGGood Instincts",
                  "BGFlash of Steel")


def _combined_run():
    return new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                   run_mode=RunMode.DAILY,
                   daily_modifiers=frozenset({DailyModifier.SPECIALIZED,
                                              DailyModifier.SEALED_DECK}))


def test_specialized_acquires_five_copies_before_sealed_choice():
    state = _combined_run()
    offered = start_neow_daily_blessing(
        state, specialized_card_key=CLEAVE.key,
        sealed_rarity_rolls=(CardRarity.COMMON,) * 100)
    assert offered.deck == (CLEAVE.key,) * 5
    assert offered.neow_daily_preview_cards == ()
    assert len(offered.neow_daily_sealed_options) == 30
    assert offered.normal_reward_deck != state.normal_reward_deck
    sealed_only = new_run((), {}, player_hp=10,
                          character=BoardGameClass.IRONCLAD,
                          run_mode=RunMode.DAILY,
                          daily_modifiers=frozenset({DailyModifier.SEALED_DECK}))
    comparison = start_neow_daily_blessing(
        sealed_only, sealed_rarity_rolls=(CardRarity.COMMON,) * 100)
    assert offered.neow_daily_sealed_options == comparison.neow_daily_sealed_options
    assert offered.normal_reward_deck == comparison.normal_reward_deck
    assert offered.rare_reward_deck == comparison.rare_reward_deck
    selected = choose_neow_daily_sealed_cards(offered, tuple(range(10)))
    assert selected.deck == ((CLEAVE.key,) * 5
                             + offered.neow_daily_sealed_options[:10])


def test_specialized_sealed_requires_defined_random_card():
    state = _combined_run()
    with pytest.raises(ValueError, match="chance outcome"):
        start_neow_daily_blessing(
            state, sealed_rarity_rolls=(CardRarity.COMMON,) * 100)
    with pytest.raises(ValueError, match="defined chance outcome"):
        start_neow_daily_blessing(
            state, specialized_card_key="missing",
            sealed_rarity_rolls=(CardRarity.COMMON,) * 100)


def test_daily_reward_order_with_allstar_and_heirloom():
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.IRONCLAD, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.HEIRLOOM,
                                               DailyModifier.ALLSTAR,
                                               DailyModifier.SPECIALIZED,
                                               DailyModifier.SEALED_DECK}),
                    boss_relic_deck=(COFFEE_DRIPPER.key,),
                    relic_catalog={COFFEE_DRIPPER.key: COFFEE_DRIPPER},
                    colorless_reward_deck=COLORLESS_FIVE)
    offered = start_neow_daily_blessing(
        state, specialized_card_key=CLEAVE.key,
        sealed_rarity_rolls=(CardRarity.COMMON,) * 100)
    assert offered.pending_event_relic_key == COFFEE_DRIPPER.key
    assert offered.neow_daily_preview_cards == ()
    assert offered.deck == COLORLESS_FIVE + (CLEAVE.key,) * 5
    assert len(offered.neow_daily_sealed_options) == 30
    claimed = claim_event_relic(offered)
    chosen = choose_neow_daily_sealed_cards(claimed, tuple(range(10)))
    done = finish_neow_daily_blessing(chosen)
    assert done.relics == (COFFEE_DRIPPER,)
    assert done.neow_daily_preview_cards == ()
    assert done.neow_daily_blessing_resolved


def test_specialized_sealed_encoding_exposes_one_draw_five_gains():
    tokens = mechanic_tokens(NEOW_DAILY_SPECIALIZED_WITH_SEALED)
    assert any(token.kind == 269 and token.resource == Resource.CARD_LIBRARY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_DUPLICATE_RANDOM_CARD
               and token.resource == Resource.CARD_LIBRARY
               and token.amount == math.log1p(5) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_DUPLICATE_RANDOM_CARD
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    gain_index = next(index for index, token in enumerate(tokens)
                      if token.effect_type == EffectType.GAIN_DUPLICATE_RANDOM_CARD)
    offer_index = next(index for index, token in enumerate(tokens)
                       if token.kind == 270)
    assert gain_index < offer_index
    assert SemanticEntityEncoder()(NEOW_DAILY_SPECIALIZED_WITH_SEALED).shape == (64,)
    with pytest.raises(ValueError, match="duplicate random card gain"):
        Effect(EffectType.GAIN_DUPLICATE_RANDOM_CARD, 0, Target.SELF)
