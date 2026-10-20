"""Daily Allstar displays five rotating colorless cards without obtaining them."""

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


def test_allstar_reveals_five_rotating_cards_without_acquiring_them():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.ALLSTAR}),
                    colorless_reward_deck=("BGBlind", "BGFinesse", "BGTrip"))
    revealed = start_neow_daily_blessing(state)
    assert revealed.neow_daily_preview_cards == (
        "BGBlind", "BGFinesse", "BGTrip", "BGBlind", "BGFinesse")
    assert revealed.colorless_reward_deck == ("BGTrip", "BGBlind", "BGFinesse")
    assert revealed.deck == state.deck == ()
    assert not revealed.neow_daily_blessing_resolved
    with pytest.raises(ValueError, match="resolve daily Neow"):
        enter_room(revealed, RoomKind.COMBAT)
    finished = finish_neow_daily_blessing(revealed)
    assert finished.neow_daily_preview_cards == ()
    assert finished.neow_daily_blessing_resolved
    assert enter_room(finished, RoomKind.COMBAT).current_room == RoomKind.COMBAT


def test_allstar_has_reveal_mechanic_without_master_deck_gain():
    tokens = mechanic_tokens(NEOW_DAILY_ALLSTAR)
    assert any(token.effect_type == EffectType.REVEAL_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               and token.amount == math.log1p(5) for token in tokens)
    assert not any(token.effect_type == EffectType.REVEAL_RANDOM_COLORLESS_CARDS
                   and token.resource == Resource.MASTER_DECK_CARDS
                   for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_ALLSTAR).shape == (64,)
    with pytest.raises(ValueError, match="reveal requires"):
        Effect(EffectType.REVEAL_RANDOM_COLORLESS_CARDS, 0, Target.SELF)


def test_allstar_and_heirloom_preserve_reward_order():
    state = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.HEIRLOOM,
                                               DailyModifier.ALLSTAR}),
                    boss_relic_deck=(COFFEE_DRIPPER.key,),
                    relic_catalog={COFFEE_DRIPPER.key: COFFEE_DRIPPER},
                    colorless_reward_deck=("BGBlind",))
    offered = start_neow_daily_blessing(state)
    assert offered.pending_event_relic_key == COFFEE_DRIPPER.key
    assert offered.neow_daily_preview_cards == ("BGBlind",) * 5
    with pytest.raises(ValueError, match="resolve daily Neow rewards"):
        finish_neow_daily_blessing(offered)
    finished = finish_neow_daily_blessing(claim_event_relic(offered))
    assert finished.relics == (COFFEE_DRIPPER,)
    assert finished.neow_daily_preview_cards == ()
