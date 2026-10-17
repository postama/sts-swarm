"""A named run relic gain equips its mechanics and exposes them to the model."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RelicDefinition, Resource,
                           RoomKind, Target, Trigger, TriggeredEffect,
                           choose_event_option, enter_room, new_run, start_event)


def _relic(key: str) -> RelicDefinition:
    return RelicDefinition(key, (TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    )),))


def _event(relic: RelicDefinition) -> EventDefinition:
    return EventDefinition("specific relic", (EventOptionDefinition("take", (
        Effect(EffectType.GAIN_SPECIFIC_RELIC, 1, Target.SELF, relic=relic),
    )),))


def test_specific_relic_gain_uses_shared_equip_transition():
    relic = _relic("test relic")
    state = start_event(enter_room(new_run((), {}, player_hp=5, gold=1),
                                   RoomKind.EVENT), _event(relic))
    result = choose_event_option(state, "take")
    assert result.relics == (relic,)
    assert result.gold == 3
    assert result.event_resolved
    assert state.relics == () and state.gold == 1


def test_specific_relic_gain_encodes_nested_relic_mechanics_without_its_name():
    first = _event(_relic("first name"))
    renamed = _event(_relic("second name"))
    assert mechanic_tokens(first) == mechanic_tokens(renamed)
    tokens = mechanic_tokens(first)
    assert any(token.effect_type == EffectType.GAIN_SPECIFIC_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
    assert any(token.kind == 194 for token in tokens)


def test_specific_relic_effect_rejects_missing_or_unrelated_relic():
    with pytest.raises(ValueError, match="specific relic gain"):
        Effect(EffectType.GAIN_SPECIFIC_RELIC, 1, Target.SELF)
    with pytest.raises(ValueError, match="relic is allowed only"):
        Effect(EffectType.HEAL, 1, Target.SELF, relic=_relic("wrong"))
