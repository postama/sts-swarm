from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_energy_multiplier_applies_after_play_cost_and_is_encoded():
    double = CardDefinition("double", 1, (
        Effect(EffectType.MULTIPLY_ENERGY, 2, Target.SELF),
    ))
    state = new_game(deck=(double.key,), cards={double.key: double},
                     hand_size=1, max_energy=3)
    result = step(state, PlayCard(0))
    assert (state.energy, result.energy) == (3, 4)
    assert any(token.effect_type == EffectType.MULTIPLY_ENERGY
               and token.amount > 0 for token in mechanic_tokens(double))
