"""Ascension259Patch adds Ascender's Bane at Exordium setup from level 5."""

from dataclasses import replace

import math
import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ASCENDERS_BANE_START, AscensionStartingCard,
                           BoardGameClass, Resource, RunMode,
                           RunRegion, new_run)
from spire_rl.game.content.board_game.cards import ASCENDERS_BANE, STRIKE_RED


@pytest.mark.parametrize("ascension,adds_bane", ((0, False), (4, False),
                                                 (5, True), (20, True)))
def test_character_start_adds_bane_at_source_threshold(ascension, adds_bane):
    cards = {STRIKE_RED.key: STRIKE_RED}
    start = new_run((STRIKE_RED.key,), cards, player_hp=10,
                    character=BoardGameClass.IRONCLAD, ascension=ascension)
    expected = ((ASCENDERS_BANE.key,) if adds_bane else ()) + (STRIKE_RED.key,)
    assert start.deck == expected
    assert (ASCENDERS_BANE.key in start.cards) == adds_bane
    assert cards == {STRIKE_RED.key: STRIKE_RED}


def test_bane_start_only_applies_in_first_exordium_room_and_to_daily():
    kwargs = dict(player_hp=10, character=BoardGameClass.SILENT, ascension=5)
    assert new_run((), {}, **kwargs, run_mode=RunMode.DAILY).deck == (
        ASCENDERS_BANE.key,)
    assert new_run((), {}, **kwargs, region=RunRegion.CITY).deck == ()
    assert new_run((), {}, **kwargs, floor_number=2).deck == ()
    assert new_run((), {}, player_hp=10, ascension=5).deck == ()


def test_start_rule_exposes_threshold_and_nonpurgeable_curse_mechanics():
    tokens = mechanic_tokens(ASCENDERS_BANE_START)
    assert any(token.kind == 261
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(5) for token in tokens)
    assert mechanic_tokens(ASCENDERS_BANE)[1:] == tokens[3:]
    renamed = replace(ASCENDERS_BANE_START,
                      card=replace(ASCENDERS_BANE, key="renamed"))
    assert mechanic_tokens(renamed) == tokens
    assert SemanticEntityEncoder()(ASCENDERS_BANE_START).shape == (64,)
    with pytest.raises(ValueError, match="starting card"):
        AscensionStartingCard(-1, ASCENDERS_BANE)
