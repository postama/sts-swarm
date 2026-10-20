"""Board-game Shiny grants five rare cards at daily-run setup."""

import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, DailyModifier, EffectType, Resource,
                           RunMode, finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.neow import NEOW_DAILY_SHINY


def test_shiny_gains_five_physical_rare_cards():
    state = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                    run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.SHINY}))
    first_five = state.rare_reward_deck[:5]
    assert len(first_five) == 5
    gained = start_neow_daily_blessing(state)
    assert gained.deck == first_five
    assert gained.rare_reward_deck == state.rare_reward_deck[5:]
    assert gained.neow_daily_preview_cards == ()
    assert state.deck == ()
    assert finish_neow_daily_blessing(gained).neow_daily_blessing_resolved


def test_shiny_uses_shared_rare_gain_for_model_inputs():
    tokens = mechanic_tokens(NEOW_DAILY_SHINY)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RARE_CARDS
               and token.resource == Resource.RARE_REWARD_CARDS
               and token.amount == math.log1p(5) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RARE_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_SHINY).shape == (64,)
