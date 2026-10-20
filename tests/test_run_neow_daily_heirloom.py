"""Daily Heirloom uses the board game's physical Boss relic deck."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, DailyModifier, Effect, EffectType,
                           Resource, RoomKind, RunMode, Target,
                           claim_event_relic, enter_room,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.relics import (ANCHOR, COFFEE_DRIPPER,
                                                      EMPTY_CAGE, SOZU)
from spire_rl.game.content.board_game.cards import CARDS, PARASITE, STRIKE_RED
from spire_rl.game.neow import NEOW_DAILY_HEIRLOOM


def test_heirloom_uses_boss_relic_deck_then_resolves_acquisition():
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT,
                    run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.HEIRLOOM}),
                    relic_deck=(ANCHOR.key,),
                    boss_relic_deck=(COFFEE_DRIPPER.key, SOZU.key),
                    relic_catalog={ANCHOR.key: ANCHOR,
                                   COFFEE_DRIPPER.key: COFFEE_DRIPPER,
                                   SOZU.key: SOZU})
    offered = start_neow_daily_blessing(state)
    assert offered.pending_event_relic_key == COFFEE_DRIPPER.key
    assert offered.boss_relic_deck == (SOZU.key, COFFEE_DRIPPER.key)
    assert offered.relic_deck == (ANCHOR.key,)
    assert not offered.neow_daily_blessing_resolved
    with pytest.raises(ValueError, match="resolve daily Neow rewards"):
        finish_neow_daily_blessing(offered)
    with pytest.raises(ValueError, match="resolve daily Neow"):
        enter_room(offered, RoomKind.COMBAT)
    claimed = claim_event_relic(offered)
    assert claimed.relics == (COFFEE_DRIPPER,)
    assert claimed.boss_relic_deck == (SOZU.key,)
    finished = finish_neow_daily_blessing(claimed)
    assert finished.neow_daily_blessing_resolved
    assert enter_room(finished, RoomKind.COMBAT).current_room == RoomKind.COMBAT
    assert state.relics == ()


def test_heirloom_definition_and_unsupported_modifiers_are_explicit():
    tokens = mechanic_tokens(NEOW_DAILY_HEIRLOOM)
    assert any(token.kind == 251 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_BOSS_RELIC
               and token.resource == Resource.OWNED_RELICS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 273
               and token.resource == Resource.BOSS_RELIC_REWARD_DECK
               for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_HEIRLOOM).shape == (64,)
    with pytest.raises(ValueError, match="random Boss relic"):
        Effect(EffectType.GAIN_RANDOM_BOSS_RELIC, 0, Target.SELF)
    with pytest.raises(ValueError, match="daily modifiers"):
        new_run((), {}, player_hp=10,
                daily_modifiers=frozenset({DailyModifier.HEIRLOOM}))
    unsupported = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                          daily_modifiers=frozenset({DailyModifier.DRAFT}))
    with pytest.raises(NotImplementedError, match="modifier behavior"):
        start_neow_daily_blessing(unsupported)


def test_heirloom_boss_relic_equip_uses_shared_card_and_hp_rules():
    state = new_run((STRIKE_RED.key, PARASITE.key), CARDS, player_hp=6,
                    run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.HEIRLOOM}),
                    boss_relic_deck=(EMPTY_CAGE.key,),
                    relic_catalog={EMPTY_CAGE.key: EMPTY_CAGE})
    offered = start_neow_daily_blessing(state)
    claimed = claim_event_relic(offered, remove_card_indices=(0, 1))
    assert claimed.deck == ()
    assert claimed.player_hp == 4
    assert claimed.relics == ()
    assert claimed.boss_relic_deck == ()
    assert finish_neow_daily_blessing(claimed).neow_daily_blessing_resolved
