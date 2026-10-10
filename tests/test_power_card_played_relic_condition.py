import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, RelicDefinition, Resource, Target, Trigger,
                           UseRelic, legal_actions, new_game, step)


RELIC = RelicDefinition("power-turn-energy", (), active_effects=(
    Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),
), active_uses_per_combat=1, active_requires_power_played_this_turn=True)
POWER = CardDefinition("power-for-relic", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), power=True)
SKILL = CardDefinition("skill-for-relic", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))
CARDS = {card.key: card for card in (POWER, SKILL)}


def test_relic_action_requires_power_played_during_current_turn():
    state = new_game(deck=(), cards=CARDS, relics=(RELIC,), enemy_attack=0)
    state.hand = [SKILL.key, POWER.key]
    assert UseRelic(0) not in legal_actions(state)
    skilled = step(state, PlayCard(0))
    assert UseRelic(0) not in legal_actions(skilled)
    powered = step(skilled, PlayCard(0))
    assert powered.power_cards_played_this_turn == 1
    assert UseRelic(0) in legal_actions(powered)
    used = step(powered, UseRelic(0))
    assert (used.energy, used.relic_uses) == (5, [1])
    assert UseRelic(0) not in legal_actions(used)
    next_turn = step(powered, EndTurn())
    assert next_turn.power_cards_played_this_turn == 0
    assert UseRelic(0) not in legal_actions(next_turn)


def test_power_turn_condition_is_typed_and_requires_relic_action():
    marker = next(t for t in mechanic_tokens(RELIC) if t.kind == 69)
    assert marker.resource == Resource.POWERS_PLAYED_THIS_TURN
    assert marker.trigger == Trigger.POWER_CARD_PLAYED
    assert marker.amount == math.log1p(1)
    with pytest.raises(ValueError, match="Power-play activation"):
        RelicDefinition("invalid", (), active_requires_power_played_this_turn=True)
