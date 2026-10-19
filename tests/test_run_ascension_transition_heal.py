"""Ascension259Patch replaces healing on board-game dungeon transitions."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ASCENSION_TRANSITION_HEAL,
                           AscensionTransitionHeal, Effect, EffectType,
                           Resource, RunRegion, Target, advance_region, new_run)


@pytest.mark.parametrize("ascension,hp,expected", (
    (0, 2, 10), (5, 2, 10), (6, 2, 6), (20, 2, 6),
    (6, 9, 10), (20, 10, 10)))
def test_act_transition_healing_uses_source_cutoff(ascension, hp, expected):
    state = new_run((), {}, player_hp=hp, player_max_hp=10,
                    ascension=ascension)
    city = advance_region(state, RunRegion.CITY)
    assert city.player_hp == expected
    assert city.player_max_hp == 10
    assert state.player_hp == hp


def test_healing_rule_encodes_threshold_and_both_existing_hp_effects():
    tokens = mechanic_tokens(ASCENSION_TRANSITION_HEAL)
    assert any(token.kind == 266 and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(6) for token in tokens)
    assert any(token.effect_type == EffectType.HEAL_TO_MAX_HP for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.amount == math.log1p(4) for token in tokens)
    assert SemanticEntityEncoder()(ASCENSION_TRANSITION_HEAL).shape == (64,)
    with pytest.raises(ValueError, match="transition heal"):
        AscensionTransitionHeal(6, Effect(EffectType.HEAL, 1, Target.SELF),
                                Effect(EffectType.HEAL, 4, Target.SELF))
