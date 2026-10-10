import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PotionDefinition,
                           RelicDefinition, Resource, Target, Trigger,
                           TriggeredEffect, UsePotion, new_game, step)


RELIC = RelicDefinition("one-shuffle-strength", (
    TriggeredEffect(Trigger.DRAW_PILE_SHUFFLED, 1.0, (
        Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),
    ), max_triggers_per_combat=1),
))
SHUFFLE = PotionDefinition("shuffle", (
    Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF),
))


def test_trigger_limit_persists_across_turns_and_clones():
    state = new_game(deck=(), relics=(RELIC,), potions=(SHUFFLE, SHUFFLE),
                     enemy_attack=0)
    first = step(state, UsePotion(0))
    assert first.player_strength == 1
    assert state.player_strength == 0
    second_turn = step(first, EndTurn())
    second = step(second_turn, UsePotion(0))
    assert second.player_strength == 1
    assert second_turn.player_strength == 1


def test_combat_limit_is_validated_and_encoded():
    tokens = mechanic_tokens(RELIC)
    limit = next(t for t in tokens if t.kind == 68)
    assert limit.resource == Resource.TRIGGER_USES_THIS_COMBAT
    assert limit.amount == math.log1p(1)
    with pytest.raises(ValueError, match="per-combat"):
        TriggeredEffect(Trigger.DRAW_PILE_SHUFFLED, 1.0, (),
                        max_triggers_per_combat=0)
