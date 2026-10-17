"""Moai Head and Mind Bloom full healing scales with current maximum HP.

Sources: events/BGTheMoaiHead.java, events/BGMindBloom.java.
"""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)


EVENT = EventDefinition("full heal probe", (EventOptionDefinition("heal", (
    Effect(EffectType.HEAL_TO_MAX_HP, 0, Target.SELF),
)),))


@pytest.mark.parametrize(("hp", "max_hp"), ((1, 10), (7, 10), (15, 15)))
def test_full_heal_scales_to_current_max_hp(hp, max_hp):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=hp, player_max_hp=max_hp, player_block=2),
        RoomKind.EVENT), EVENT)
    healed = choose_event_option(started, "heal")
    assert healed.player_hp == max_hp
    assert healed.player_block == 2


def test_full_heal_encoder_links_hp_to_max_hp():
    tokens = mechanic_tokens(EVENT)
    effect_tokens = [token for token in tokens
                     if token.effect_type == EffectType.HEAL_TO_MAX_HP]
    assert {token.resource for token in effect_tokens} == {
        Resource.PLAYER_HP, Resource.PLAYER_MAX_HP}
    with pytest.raises(ValueError, match="full healing"):
        Effect(EffectType.HEAL_TO_MAX_HP, 3, Target.SELF)
