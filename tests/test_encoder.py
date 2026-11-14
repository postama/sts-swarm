import pytest
import torch

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (
    CARDS, LUCKY_SHIELD, CardDefinition, Effect, EffectType, EnemyDefinition, RelicDefinition,
    Resource, Target, Trigger, TriggeredEffect,
)


def test_single_and_batched_variable_length_entities_have_fixed_width():
    composite = CardDefinition("composite", 2, (
        Effect(EffectType.DEAL_DAMAGE, 8, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 5, Target.SELF),
    ))
    multi_trigger = RelicDefinition("multi", (
        TriggeredEffect(Trigger.TURN_START, 0.5,
                        (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),)),
        TriggeredEffect(Trigger.TURN_START, 1.0,
                        (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),)),
    ))
    entities = [CARDS["strike"], composite, LUCKY_SHIELD, multi_trigger]
    model = SemanticEntityEncoder(embedding_dim=32, heads=4, layers=1)
    assert model(entities).shape == (4, 32)
    assert model(composite).shape == (32,)
    assert torch.isfinite(model(entities)).all()


def test_display_key_is_not_part_of_mechanics():
    original = CARDS["strike"]
    renamed = CardDefinition("unseen_name", original.cost, original.effects)
    assert mechanic_tokens(original) == mechanic_tokens(renamed)
    model = SemanticEntityEncoder(embedding_dim=16, layers=1)
    torch.testing.assert_close(model(original), model(renamed))


def test_padding_does_not_change_a_short_entity_embedding():
    long_card = CardDefinition("long", 2, (
        Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
    ))
    model = SemanticEntityEncoder(embedding_dim=16, layers=1)
    single = model(CARDS["strike"])
    batched = model([CARDS["strike"], long_card])[0]
    torch.testing.assert_close(single, batched, atol=1e-6, rtol=1e-6)


def test_numeric_magnitudes_and_probability_remain_scalar_inputs():
    six = CARDS["strike"]
    twelve = CardDefinition("twelve", 1, (Effect(EffectType.DEAL_DAMAGE, 12, Target.ENEMY),))
    assert mechanic_tokens(six)[-1].effect_type == mechanic_tokens(twelve)[-1].effect_type
    assert mechanic_tokens(six)[-1].amount < mechanic_tokens(twelve)[-1].amount
    assert mechanic_tokens(LUCKY_SHIELD)[2].probability == pytest.approx(1 / 6)


@pytest.mark.parametrize("effect_type,resource", (
    (EffectType.APPLY_WEAK, Resource.ENEMY_WEAK),
    (EffectType.APPLY_VULNERABLE, Resource.ENEMY_VULNERABLE),
))
def test_chosen_enemy_tokens_keep_enemy_resource_type(effect_type, resource):
    card = CardDefinition("chosen-token", 1, (
        Effect(effect_type, 1, Target.CHOSEN_ENEMY),))
    assert any(token.effect_type == effect_type
               and token.target == Target.CHOSEN_ENEMY
               and token.resource == resource
               for token in mechanic_tokens(card))


def test_gradients_reach_semantic_and_numeric_parameters():
    model = SemanticEntityEncoder(embedding_dim=16, layers=1)
    output = model([CARDS["strike"], CARDS["defend"], LUCKY_SHIELD])
    output.square().sum().backward()
    assert model.effect_embedding.weight.grad is not None
    assert model.numeric.weight.grad is not None
    assert model.numeric.weight.grad.abs().sum() > 0


def test_empty_batch_and_overlong_entity_are_rejected():
    model = SemanticEntityEncoder(max_tokens=3)
    with pytest.raises(ValueError):
        model([])
    with pytest.raises(ValueError):
        model(CARDS["strike"])


def test_enemy_mechanics_have_semantic_tokens_and_fixed_width():
    enemy = EnemyDefinition("example", hp=9, attack=1)
    tokens = mechanic_tokens(enemy)
    assert tokens[2].amount > tokens[3].amount
    model = SemanticEntityEncoder(embedding_dim=16, layers=1)
    assert model(enemy).shape == (16,)
