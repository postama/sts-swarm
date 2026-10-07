import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, Trigger, new_game, step)


def test_apply_power_stacks_shared_effects_and_clones_independently():
    power = PowerDefinition("test_power", (
        Effect(EffectType.GAIN_ORB_PASSIVE_BONUS, 2, Target.SELF),))
    card = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=power),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    first = step(state, PlayCard(0))
    assert first.power_stacks == {"test_power": 2}
    assert first.orb_passive_bonus == 4
    assert state.power_stacks == {}
    first.hand = [card.key]
    second = step(first, PlayCard(0))
    assert second.power_stacks == {"test_power": 4}
    assert second.orb_passive_bonus == 8
    assert first.power_stacks == {"test_power": 2}


def test_power_and_applying_card_encode_per_stack_mechanics_without_key():
    power = PowerDefinition("first", (
        Effect(EffectType.GAIN_ORB_EVOKE_BONUS, 1, Target.SELF),))
    renamed = PowerDefinition("renamed", power.stack_effects)
    card = CardDefinition("apply", 1, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power),))
    assert mechanic_tokens(power) == mechanic_tokens(renamed)
    assert any(token.trigger == Trigger.POWER_STACK for token in mechanic_tokens(power))
    assert any(token.effect_type == EffectType.GAIN_ORB_EVOKE_BONUS
               for token in mechanic_tokens(card))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)([power, card]).shape == (2, 16)


def test_power_definition_and_apply_target_validation():
    with pytest.raises(ValueError):
        PowerDefinition("empty", ())
    with pytest.raises(ValueError):
        Effect(EffectType.APPLY_POWER, 1, Target.SELF)
    power = PowerDefinition("power", (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
    with pytest.raises(ValueError):
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=power)
