"""Ascension259Patch reduces board-game starting maximum HP at level 2."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ASCENSION_START_MAX_HP_LOSS, AscensionMaxHpLoss,
                           BoardGameClass, Resource, RunRegion, new_run)
from spire_rl.game.content.board_game.cards import ASCENDERS_BANE


@pytest.mark.parametrize("ascension,hp,max_hp,has_bane", (
    (0, 10, 10, False), (1, 10, 10, False),
    (2, 9, 9, False), (4, 9, 9, False),
    (5, 9, 9, True), (20, 9, 9, True)))
def test_starting_maximum_hp_threshold(ascension, hp, max_hp, has_bane):
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.DEFECT, ascension=ascension)
    assert (state.player_hp, state.player_max_hp) == (hp, max_hp)
    assert (ASCENDERS_BANE.key in state.deck) == has_bane


def test_starting_loss_clamps_current_hp_and_only_applies_in_exordium():
    kwargs = dict(player_hp=9, player_max_hp=10,
                  character=BoardGameClass.WATCHER, ascension=2)
    start = new_run((), {}, **kwargs)
    assert (start.player_hp, start.player_max_hp) == (9, 9)
    city = new_run((), {}, **kwargs, region=RunRegion.CITY)
    assert (city.player_hp, city.player_max_hp) == (9, 10)
    with pytest.raises(ValueError, match="maximum HP must remain positive"):
        new_run((), {}, player_hp=1, character=BoardGameClass.IRONCLAD,
                ascension=2)


def test_starting_hp_loss_has_typed_threshold_and_magnitude():
    tokens = mechanic_tokens(ASCENSION_START_MAX_HP_LOSS)
    assert len(tokens) == 3
    assert tokens[1].kind == 262
    assert tokens[1].resource == Resource.PLAYER_MAX_HP
    assert tokens[1].amount == math.log1p(2)
    assert tokens[2].kind == 263
    assert tokens[2].resource == Resource.PLAYER_MAX_HP
    assert tokens[2].amount == math.log1p(1)
    assert SemanticEntityEncoder()(ASCENSION_START_MAX_HP_LOSS).shape == (64,)
    with pytest.raises(ValueError, match="maximum HP loss"):
        AscensionMaxHpLoss(2, 0)
