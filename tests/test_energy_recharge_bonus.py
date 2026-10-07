from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step


def test_energy_recharge_bonus_stacks_and_applies_on_next_turn_only():
    power = CardDefinition("recharge", 1, (
        Effect(EffectType.GAIN_ENERGY_PER_TURN, 2, Target.SELF),), power=True)
    state = new_game(deck=(power.key,), cards={power.key: power}, hand_size=1,
                     enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.energy == state.energy - 1
    assert played.extra_energy_per_turn == 2
    next_turn = step(played, EndTurn())
    assert next_turn.energy == state.max_energy + 2
    assert next_turn.max_energy == state.max_energy
    assert state.extra_energy_per_turn == 0


def test_recharge_bonus_is_distinct_from_immediate_energy_in_encoder():
    now = CardDefinition("now", 0, (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),))
    later = CardDefinition("later", 0, (Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),))
    assert mechanic_tokens(now) != mechanic_tokens(later)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(later).shape == (16,)
