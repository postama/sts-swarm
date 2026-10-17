"""Face Trader's max-HP-scaled touch damage uses the shared run damage rule.

Source: events/BGFaceTrader.java.
"""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.definitions import DamageKind


DAMAGE = Effect(EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP, 10, Target.SELF)
EVENT = EventDefinition("max HP damage probe", (EventOptionDefinition("touch", (DAMAGE,)),))


@pytest.mark.parametrize(("max_hp", "block", "expected_hp", "expected_block"), (
    (8, 0, 7, 0),
    (20, 1, 9, 0),
    (30, 1, 8, 0),
    (30, 4, 10, 1),
))
def test_max_hp_damage_floors_tenths_and_spends_block(max_hp, block,
                                                      expected_hp, expected_block):
    state = start_event(enter_room(new_run(
        (), {}, player_hp=min(10, max_hp), player_max_hp=max_hp,
        player_block=block),
        RoomKind.EVENT), EVENT)
    result = choose_event_option(state, "touch")
    assert (result.player_hp, result.player_block) == (expected_hp, expected_block)


def test_scaled_damage_encoder_links_max_hp_block_and_hp():
    tokens = mechanic_tokens(EVENT)
    effect_tokens = [token for token in tokens
                     if token.effect_type == EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP]
    assert {token.resource for token in effect_tokens} == {
        Resource.PLAYER_MAX_HP, Resource.PLAYER_BLOCK, Resource.PLAYER_HP}
    assert all(token.amount == pytest.approx(math.log1p(0.1))
               for token in effect_tokens)
    assert all(token.damage_kind == DamageKind.NORMAL
               for token in effect_tokens if token.resource != Resource.PLAYER_MAX_HP)


def test_scaled_damage_requires_positive_divisor_and_self_target():
    with pytest.raises(ValueError, match="positive HP divisor"):
        Effect(EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP, 0, Target.SELF)
    with pytest.raises(ValueError, match="positive HP divisor"):
        Effect(EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP, 10, Target.ENEMY)
