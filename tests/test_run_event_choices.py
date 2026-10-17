"""Shared run-event choices use ordered effects and one event-room action."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)


EVENT = EventDefinition("test event", (
    EventOptionDefinition("risky", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.HEAL, 3, Target.SELF),
        Effect(EffectType.GAIN_GOLD, 4, Target.SELF),
    )),
    EventOptionDefinition("leave"),
))


def test_event_choice_resolves_effects_in_order_and_only_once():
    state = enter_room(new_run((), {}, player_hp=10, gold=1), RoomKind.EVENT)
    started = start_event(state, EVENT)
    chosen = choose_event_option(started, "risky")
    assert (chosen.player_hp, chosen.gold) == (10, 5)
    assert chosen.event_resolved and chosen.active_event is None
    assert started.player_hp == 10 and started.gold == 1
    with pytest.raises(ValueError, match="no active event"):
        choose_event_option(chosen, "leave")
    with pytest.raises(ValueError, match="unresolved event room"):
        start_event(chosen, EVENT)
    with pytest.raises(ValueError, match="unknown event option"):
        choose_event_option(started, "missing")


def test_event_representation_preserves_options_and_shared_resources():
    tokens = mechanic_tokens(EVENT)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert [token.effect_type for token in tokens if token.kind == 5] == [
        EffectType.LOSE_HP, EffectType.HEAL, EffectType.GAIN_GOLD]
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
    renamed = EventDefinition("renamed", (
        EventOptionDefinition("different", EVENT.options[0].effects),
        EventOptionDefinition("elsewhere"),
    ))
    assert mechanic_tokens(renamed) == tokens
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(EVENT).shape == (16,)
