"""Rulebook v2.30: Night Terrors prevents Rest at campfires."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, DailyModifier, Resource, RoomKind, RunMode,
                           Trigger, enter_room, finish_neow_daily_blessing,
                           new_run, recall_at_campfire, rest_at_campfire,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.relics import COFFEE_DRIPPER
from spire_rl.game.daily_modifiers import NIGHT_TERRORS


def _daily_campfire(*, night_terrors: bool):
    modifiers = (frozenset({DailyModifier.NIGHT_TERRORS})
                 if night_terrors else frozenset())
    run = new_run((), {}, player_hp=4, player_max_hp=10,
                  run_mode=RunMode.DAILY, daily_modifiers=modifiers)
    run = start_neow_daily_blessing(run)
    if not run.neow_daily_blessing_resolved:
        run = finish_neow_daily_blessing(run)
    return enter_room(run, RoomKind.CAMPFIRE)


def test_night_terrors_blocks_rest_but_not_other_campfire_actions():
    campfire = _daily_campfire(night_terrors=True)
    with pytest.raises(ValueError, match="daily modifier"):
        rest_at_campfire(campfire)
    recalled = recall_at_campfire(campfire)
    assert ActKey.RUBY in recalled.act_keys
    assert recalled.player_hp == 4
    assert rest_at_campfire(_daily_campfire(night_terrors=False)).player_hp == 7


def test_night_terrors_reuses_coffee_dripper_rest_restriction_tokens():
    restriction = next(token for token in mechanic_tokens(NIGHT_TERRORS)
                       if token.trigger == Trigger.CAMPFIRE_REST)
    assert restriction in mechanic_tokens(COFFEE_DRIPPER)
    assert restriction.resource == Resource.PLAYER_HP
    assert SemanticEntityEncoder()(NIGHT_TERRORS).shape == (64,)
