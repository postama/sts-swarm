"""The board-game event die reuses relic die mechanics and explicit RNG."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.relics import (GAMBLING_CHIP, THE_ABACUS,
                                                      TOOLBOX)


EVENT = EventDefinition("die", (EventOptionDefinition("roll", (
    Effect(EffectType.ROLL_EVENT_DIE, 4, Target.SELF),
    Effect(EffectType.GAIN_GOLD, 2, Target.SELF,
           required_event_die_success=True),
    Effect(EffectType.LOSE_HP, 1, Target.SELF,
           required_event_die_success=False),
)),))


def _roll(seed, relics=()):
    return choose_event_option(start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed, relics=relics),
        RoomKind.EVENT), EVENT), "roll")


@pytest.mark.parametrize("seed,relics,rolls,success", (
    (0, (), (6,), True),
    (11, (), (2,), False),
    (4, (THE_ABACUS,), (3,), True),
    (3, (TOOLBOX,), (1,), True),
    (3, (GAMBLING_CHIP,), (1, 5), True),
    (11, (GAMBLING_CHIP,), (2, 2), False),
    (4, (THE_ABACUS, GAMBLING_CHIP), (3,), True),
))
def test_die_success_modifiers_and_failure_only_reroll(seed, relics, rolls, success):
    state = _roll(seed, relics)
    assert state.event_die_rolls == rolls
    assert state.event_die_success is success
    assert state.gold == (2 if success else 0)
    assert state.player_hp == (10 if success else 9)


def test_roll_is_replayable_and_encoder_exposes_outcome_conditions():
    first = _roll(3, (GAMBLING_CHIP,))
    assert first == _roll(3, (GAMBLING_CHIP,))
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.ROLL_EVENT_DIE
               and token.resource == Resource.DIE_ROLL for token in tokens)
    assert any(token.kind == 213 and token.probability == 0.5
               for token in tokens)
    assert any(token.kind == 214 for token in tokens)
    assert any(token.kind == 215 for token in tokens)
    with pytest.raises(ValueError, match="event die"):
        Effect(EffectType.ROLL_EVENT_DIE, 3, Target.SELF)
    with pytest.raises(ValueError, match="event die outcome"):
        Effect(EffectType.HEAL, 1, Target.SELF,
               required_event_die_success=1)
