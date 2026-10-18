"""Some event rewards skip the physical potion draw when Sozu intervenes."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           Trigger, choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.relics import SOZU


GUARDED = EventDefinition("guarded", (EventOptionDefinition("take", (
    Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF,
           skip_if_potion_obtain_prevented=True),
)),))
UNGUARDED = EventDefinition("unguarded", (EventOptionDefinition("take", (
    Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
)),))


def _choose(event, relics=()):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics,
        potion_deck=(BLOCK_POTION.key,)), RoomKind.EVENT), event)
    return started, choose_event_option(started, "take")


def test_prevention_condition_skips_draw_only_when_relic_blocks_gain():
    started, blocked = _choose(GUARDED, (SOZU,))
    assert blocked.pending_potion_rewards == ()
    assert blocked.potion_deck == started.potion_deck
    _, allowed = _choose(GUARDED)
    assert allowed.pending_potion_rewards == (BLOCK_POTION,)
    _, unguarded = _choose(UNGUARDED, (SOZU,))
    assert unguarded.pending_potion_rewards == (BLOCK_POTION,)


def test_encoder_exposes_potion_prevention_condition():
    tokens = mechanic_tokens(GUARDED)
    assert any(token.kind == 219
               and token.trigger == Trigger.POTION_OBTAIN_ATTEMPT
               and token.resource == Resource.OWNED_POTIONS for token in tokens)
    assert not any(token.kind == 219 for token in mechanic_tokens(UNGUARDED))
    with pytest.raises(ValueError, match="potion prevention"):
        Effect(EffectType.GAIN_GOLD, 1, Target.SELF,
               skip_if_potion_obtain_prevented=True)
