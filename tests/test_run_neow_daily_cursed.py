"""Board-game Cursed starts a daily run with two random Curses."""

import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardKind, DailyModifier, EffectType, Resource,
                           RunMode, finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.neow import NEOW_DAILY_CURSED


def test_cursed_gains_two_physical_curse_cards():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.CURSED}),
                    curse_deck=("BGInjury", "BGClumsy", "BGParasite"))
    gained = start_neow_daily_blessing(state)
    assert gained.deck == ("BGInjury", "BGClumsy")
    assert gained.curse_deck == ("BGParasite",)
    assert gained.neow_daily_preview_cards == ()
    assert state.deck == ()
    assert state.curse_deck == ("BGInjury", "BGClumsy", "BGParasite")
    assert finish_neow_daily_blessing(gained).neow_daily_blessing_resolved


def test_cursed_encodes_curse_gain_count_and_source_deck():
    tokens = mechanic_tokens(NEOW_DAILY_CURSED)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_kind == CardKind.CURSE
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.resource == Resource.CURSE_REWARD_CARDS
               for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_CURSED).shape == (64,)
