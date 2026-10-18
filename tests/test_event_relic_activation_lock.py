"""Some source events disable clickable relics until a choice resolves."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RelicDefinition, Resource,
                           RoomKind, Target, activate_run_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)


RELIC = RelicDefinition("click", (), run_active_effects=(
    Effect(EffectType.GAIN_GOLD, 1, Target.SELF),
))
LOCKED = EventDefinition("locked", (EventOptionDefinition("leave"),),
                         locks_relic_activation=True)
UNLOCKED = EventDefinition("unlocked", (EventOptionDefinition("leave"),))


def _start(event):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=(RELIC,)), RoomKind.EVENT), event)


def test_activation_is_disabled_only_while_locking_event_is_open():
    state = _start(LOCKED)
    with pytest.raises(ValueError, match="locks relic activation"):
        activate_run_relic(state, 0)
    resolved = choose_event_option(state, "leave")
    assert activate_run_relic(resolved, 0).gold == 1
    assert activate_run_relic(_start(UNLOCKED), 0).gold == 1


def test_lock_is_structured_without_event_name():
    tokens = mechanic_tokens(LOCKED)
    assert any(token.kind == 210 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert mechanic_tokens(EventDefinition("renamed", LOCKED.options,
                                         locks_relic_activation=True)) == tokens
    with pytest.raises(ValueError, match="valid options"):
        EventDefinition("bad", LOCKED.options, locks_relic_activation=1)
