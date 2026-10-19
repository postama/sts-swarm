"""Ascension259Patch starts Exordium one HP below max from level 9."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ASCENSION_START_HP_BELOW_MAX,
                           AscensionStartingHpBelowMax, BoardGameClass,
                           Resource, RunRegion, new_run)


@pytest.mark.parametrize("ascension,hp,max_hp", ((8, 9, 9),
                                                  (9, 8, 9),
                                                  (20, 8, 9)))
def test_starting_hp_is_one_below_adjusted_max_at_nine(ascension, hp, max_hp):
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.IRONCLAD, ascension=ascension)
    assert (state.player_hp, state.player_max_hp) == (hp, max_hp)


def test_starting_hp_assignment_is_exordium_only():
    kwargs = dict(player_hp=5, player_max_hp=10,
                  character=BoardGameClass.SILENT, ascension=9)
    start = new_run((), {}, **kwargs)
    assert (start.player_hp, start.player_max_hp) == (8, 9)
    city = new_run((), {}, **kwargs, region=RunRegion.CITY)
    assert (city.player_hp, city.player_max_hp) == (5, 10)


def test_hp_below_max_rule_has_typed_relationship():
    tokens = mechanic_tokens(ASCENSION_START_HP_BELOW_MAX)
    assert tokens[1].kind == 264
    assert tokens[1].resource == Resource.PLAYER_HP
    assert tokens[1].amount == math.log1p(9)
    assert tokens[2].kind == 265
    assert tokens[2].resource == Resource.PLAYER_MAX_HP
    assert tokens[2].amount == math.log1p(1)
    assert SemanticEntityEncoder()(ASCENSION_START_HP_BELOW_MAX).shape == (64,)
    with pytest.raises(ValueError, match="starting HP offset"):
        AscensionStartingHpBelowMax(9, 0)
