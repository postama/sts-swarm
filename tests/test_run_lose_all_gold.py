"""A run event can take every Gold without a fixed payment amount."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)


LOSS = Effect(EffectType.LOSE_ALL_GOLD, 0, Target.SELF)
EVENT = EventDefinition("all Gold", (EventOptionDefinition("pay", (LOSS,)),))


@pytest.mark.parametrize("gold", (0, 1, 9))
def test_all_gold_loss_can_be_chosen_at_any_balance(gold):
    started = start_event(enter_room(new_run((), {}, player_hp=10, gold=gold),
                                     RoomKind.EVENT), EVENT)
    assert choose_event_option(started, "pay").gold == 0


def test_all_gold_loss_is_typed_and_validated():
    assert any(token.effect_type == EffectType.LOSE_ALL_GOLD
               and token.resource == Resource.PLAYER_GOLD
               for token in mechanic_tokens(EVENT))
    with pytest.raises(ValueError, match="all-Gold loss"):
        Effect(EffectType.LOSE_ALL_GOLD, 1, Target.SELF)
    with pytest.raises(ValueError, match="all-Gold loss"):
        Effect(EffectType.LOSE_ALL_GOLD, 0, Target.ENEMY)
