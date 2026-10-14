"""Smith upgrades one master-deck card unless an owned relic disables it."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (RelicDefinition, Resource, Trigger, new_run,
                           RoomKind, enter_room, smith_at_campfire)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED


def test_smith_replaces_only_the_chosen_copy_with_its_upgrade():
    state = enter_room(new_run((STRIKE_RED.key, STRIKE_RED.key), CARDS,
                               player_hp=10), RoomKind.CAMPFIRE)
    result = smith_at_campfire(state, 1)
    assert result.deck == (STRIKE_RED.key, STRIKE_RED.upgrade.key)
    assert result.cards[result.deck[1]] == STRIKE_RED.upgrade
    assert state.deck == (STRIKE_RED.key, STRIKE_RED.key)
    with pytest.raises(ValueError, match="cannot be upgraded"):
        smith_at_campfire(enter_room(result, RoomKind.CAMPFIRE), 1)
    with pytest.raises(IndexError):
        smith_at_campfire(state, 2)


def test_smith_restriction_blocks_upgrade_and_is_encoded():
    blocker = RelicDefinition("smith-blocker", (), prevents_campfire_smith=True)
    state = enter_room(new_run((STRIKE_RED.key,), CARDS, player_hp=10,
                               relics=(blocker,)), RoomKind.CAMPFIRE)
    with pytest.raises(ValueError, match="disabled"):
        smith_at_campfire(state, 0)
    tokens = mechanic_tokens(blocker)
    assert any(token.kind == 151 and token.trigger == Trigger.CAMPFIRE_SMITH
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(blocker).shape == (16,)


def test_smith_and_rest_share_one_campfire_action():
    state = new_run((STRIKE_RED.key,), CARDS, player_hp=10)
    with pytest.raises(ValueError, match="unused campfire"):
        smith_at_campfire(state, 0)
    campfire = enter_room(state, RoomKind.CAMPFIRE)
    upgraded = smith_at_campfire(campfire, 0)
    with pytest.raises(ValueError, match="unused campfire"):
        smith_at_campfire(upgraded, 0)
