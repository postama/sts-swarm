"""An event can lose less Gold than its printed cap when Gold is scarce."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)


LOSS = Effect(EffectType.LOSE_GOLD_UP_TO, 1, Target.SELF)
EVENT = EventDefinition("loss", (EventOptionDefinition("leave", (LOSS,)),))


@pytest.mark.parametrize("gold,remaining", ((0, 0), (1, 0), (3, 2)))
def test_capped_gold_loss_never_requires_more_gold_than_held(gold, remaining):
    state = start_event(enter_room(new_run((), {}, player_hp=10, gold=gold),
                                   RoomKind.EVENT), EVENT)
    assert choose_event_option(state, "leave").gold == remaining


def test_capped_loss_is_distinct_from_paid_gold_in_encoder_and_validation():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.LOSE_GOLD_UP_TO
               and token.resource == Resource.PLAYER_GOLD
               for token in tokens)
    renamed = EventDefinition("other", (EventOptionDefinition("other", (LOSS,)),))
    assert mechanic_tokens(renamed) == tokens
    with pytest.raises(ValueError, match="capped Gold loss"):
        Effect(EffectType.LOSE_GOLD_UP_TO, 0, Target.SELF)
    with pytest.raises(ValueError, match="capped Gold loss"):
        Effect(EffectType.LOSE_GOLD_UP_TO, 1, Target.ENEMY)
