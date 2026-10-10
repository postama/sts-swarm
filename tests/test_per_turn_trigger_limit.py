import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, RelicDefinition, Resource,
                           Target, Trigger, TriggeredEffect, new_game, step)


POWER = PowerDefinition("one-trigger-per-turn", (), triggered_effects=(
    TriggeredEffect(Trigger.ENEMY_DEBUFF_TOKENS_APPLIED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), max_triggers_per_turn=1),
))
GRANT = CardDefinition("grant-one-trigger", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), power=True)
WEAK = CardDefinition("weak-one", 0, (
    Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
))
POISON = CardDefinition("poison-one", 0, (
    Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),
))
CARDS = {card.key: card for card in (GRANT, WEAK, POISON)}


def test_power_trigger_limit_resets_each_turn():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, WEAK.key, POISON.key]
    powered = step(state, PlayCard(0))
    once = step(powered, PlayCard(0))
    twice = step(once, PlayCard(0))
    assert once.block == twice.block == 2
    assert once.trigger_uses_this_turn == twice.trigger_uses_this_turn
    next_turn = step(twice, EndTurn())
    assert next_turn.block == 0
    next_turn.hand = [WEAK.key]
    assert step(next_turn, PlayCard(0)).block == 2


def test_relic_trigger_limit_is_independent_of_power_limit():
    relic = RelicDefinition("one-relic-trigger", (
        TriggeredEffect(Trigger.ENEMY_DEBUFF_TOKENS_APPLIED, 1.0, (
            Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        ), max_triggers_per_turn=1),
    ))
    state = new_game(deck=(), cards=CARDS, relics=(relic,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, WEAK.key, POISON.key]
    powered = step(state, PlayCard(0))
    twice = step(step(powered, PlayCard(0)), PlayCard(0))
    assert twice.block == 3


def test_trigger_limit_is_typed_model_input():
    token = next(token for token in mechanic_tokens(POWER)
                 if token.resource == Resource.TRIGGER_USES_THIS_TURN)
    assert token.amount == math.log1p(1)
    with pytest.raises(ValueError, match="per-turn trigger limit"):
        TriggeredEffect(Trigger.END_TURN, 1.0, (), max_triggers_per_turn=0)
