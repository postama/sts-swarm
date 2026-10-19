"""Pinned BGNeowEvent routes daily runs to dailyBlessing()."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, Resource, RoomKind, RunMode,
                           RunRegion, advance_region, enter_room, new_run,
                           offer_neow_starting_card,
                           start_neow_daily_blessing,
                           start_neow_quick_start_opening)
from spire_rl.game.neow import NEOW_DAILY_BLESSING


def test_daily_without_modifiers_skips_standard_neow_choices():
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT,
                    run_mode=RunMode.DAILY)
    with pytest.raises(ValueError, match="resolve daily Neow"):
        enter_room(state, RoomKind.COMBAT)
    with pytest.raises(ValueError, match="resolve daily Neow"):
        advance_region(state, RunRegion.CITY)
    with pytest.raises(ValueError, match="only be offered once"):
        offer_neow_starting_card(state)
    resolved = start_neow_daily_blessing(state)
    assert resolved.neow_daily_blessing_started
    assert resolved.neow_daily_blessing_resolved
    assert resolved.deck == state.deck and resolved.gold == state.gold
    assert enter_room(resolved, RoomKind.COMBAT).current_room == RoomKind.COMBAT
    with pytest.raises(ValueError, match="unopened daily run"):
        start_neow_daily_blessing(resolved)
    with pytest.raises(ValueError, match="completed blessing"):
        start_neow_quick_start_opening(resolved, RunRegion.CITY)


def test_daily_entry_is_typed_and_rejects_standard_run():
    standard = new_run((), {}, player_hp=10)
    with pytest.raises(ValueError, match="unopened daily run"):
        start_neow_daily_blessing(standard)
    with pytest.raises(ValueError, match="invalid run resources"):
        new_run((), {}, player_hp=10, run_mode="daily")
    tokens = mechanic_tokens(NEOW_DAILY_BLESSING)
    assert any(token.kind == 250 and token.resource == Resource.RUN_ROOM
               and token.room_kind == RoomKind.EVENT for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_BLESSING).shape == (64,)
