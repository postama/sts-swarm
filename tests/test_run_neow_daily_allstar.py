"""Daily Allstar grants five physical colorless cards under board-game rules."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, Effect, EffectType, Resource, RoomKind,
                           RunMode, Target, enter_room,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.neow import NEOW_DAILY_ALLSTAR
from spire_rl.game.content.board_game.relics import COFFEE_DRIPPER
from spire_rl.game import claim_event_relic


COLORLESS_FIVE = ("BGBlind", "BGFinesse", "BGTrip", "BGGood Instincts",
                  "BGFlash of Steel")


def test_allstar_gains_five_cards_from_physical_deck():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.ALLSTAR}),
                    colorless_reward_deck=COLORLESS_FIVE)
    gained = start_neow_daily_blessing(state)
    assert gained.deck == COLORLESS_FIVE
    assert gained.colorless_reward_deck == ()
    assert gained.neow_daily_preview_cards == ()
    assert state.deck == ()
    assert state.colorless_reward_deck == COLORLESS_FIVE
    assert not gained.neow_daily_blessing_resolved
    with pytest.raises(ValueError, match="resolve daily Neow"):
        enter_room(gained, RoomKind.COMBAT)
    finished = finish_neow_daily_blessing(gained)
    assert finished.neow_daily_preview_cards == ()
    assert finished.neow_daily_blessing_resolved
    assert enter_room(finished, RoomKind.COMBAT).current_room == RoomKind.COMBAT


def test_allstar_encodes_shared_colorless_gain_and_master_deck_gain():
    tokens = mechanic_tokens(NEOW_DAILY_ALLSTAR)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               and token.amount == math.log1p(5) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_ALLSTAR).shape == (64,)
    with pytest.raises(ValueError, match="positive self-targeted count"):
        Effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 0, Target.SELF)


def test_allstar_and_heirloom_preserve_reward_order():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.HEIRLOOM,
                                               DailyModifier.ALLSTAR}),
                    boss_relic_deck=(COFFEE_DRIPPER.key,),
                    relic_catalog={COFFEE_DRIPPER.key: COFFEE_DRIPPER},
                    colorless_reward_deck=COLORLESS_FIVE)
    offered = start_neow_daily_blessing(state)
    assert offered.pending_event_relic_key == COFFEE_DRIPPER.key
    assert offered.deck == COLORLESS_FIVE
    assert offered.neow_daily_preview_cards == ()
    with pytest.raises(ValueError, match="resolve daily Neow rewards"):
        finish_neow_daily_blessing(offered)
    finished = finish_neow_daily_blessing(claim_event_relic(offered))
    assert finished.relics == (COFFEE_DRIPPER,)
    assert finished.neow_daily_preview_cards == ()
