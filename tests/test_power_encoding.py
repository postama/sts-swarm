from spire_rl.encoding.entity_encoder import mechanic_tokens, SemanticEntityEncoder
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_power_card_has_distinct_mechanic_token():
    effect = (Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),)
    skill = CardDefinition("skill", 1, effect)
    power = CardDefinition("power", 1, effect, power=True)
    assert mechanic_tokens(skill) != mechanic_tokens(power)
    encoder = SemanticEntityEncoder(embedding_dim=16, layers=1)
    assert encoder(power).shape == (16,)
