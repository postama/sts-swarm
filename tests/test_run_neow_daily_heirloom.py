"""Daily Heirloom draws one physical non-boss relic in the pinned mod."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, DailyModifier, EffectType, Resource,
                           RoomKind, RunMode, claim_event_relic, enter_room,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.relics import ANCHOR, BLOOD_VIAL
from spire_rl.game.neow import NEOW_DAILY_HEIRLOOM


def test_heirloom_uses_shared_relic_deck_then_resolves_acquisition():
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT,
                    run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.HEIRLOOM}),
                    relic_deck=(ANCHOR.key, BLOOD_VIAL.key),
                    relic_catalog={ANCHOR.key: ANCHOR,
                                   BLOOD_VIAL.key: BLOOD_VIAL})
    offered = start_neow_daily_blessing(state)
    assert offered.pending_event_relic_key == ANCHOR.key
    assert offered.relic_deck == (BLOOD_VIAL.key, ANCHOR.key)
    assert not offered.neow_daily_blessing_resolved
    with pytest.raises(ValueError, match="resolve daily Neow rewards"):
        finish_neow_daily_blessing(offered)
    with pytest.raises(ValueError, match="resolve daily Neow"):
        enter_room(offered, RoomKind.COMBAT)
    claimed = claim_event_relic(offered)
    assert claimed.relics == (ANCHOR,)
    finished = finish_neow_daily_blessing(claimed)
    assert finished.neow_daily_blessing_resolved
    assert enter_room(finished, RoomKind.COMBAT).current_room == RoomKind.COMBAT
    assert state.relics == ()


def test_heirloom_definition_and_unsupported_modifiers_are_explicit():
    tokens = mechanic_tokens(NEOW_DAILY_HEIRLOOM)
    assert any(token.kind == 251 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC
               and token.resource == Resource.OWNED_RELICS
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_HEIRLOOM).shape == (64,)
    with pytest.raises(ValueError, match="daily modifiers"):
        new_run((), {}, player_hp=10,
                daily_modifiers=frozenset({DailyModifier.HEIRLOOM}))
    unsupported = new_run((), {}, player_hp=10, run_mode=RunMode.DAILY,
                          daily_modifiers=frozenset({DailyModifier.ALLSTAR}))
    with pytest.raises(NotImplementedError, match="modifier behavior"):
        start_neow_daily_blessing(unsupported)
