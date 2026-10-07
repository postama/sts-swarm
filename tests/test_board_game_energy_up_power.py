from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.powers import ENERGY_UP, POWERS


def test_energy_up_power_stacks_on_future_recharge():
    assert POWERS[ENERGY_UP.key] is ENERGY_UP
    apply = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ENERGY_UP),))
    state = new_game(deck=(apply.key,), cards={apply.key: apply}, hand_size=1,
                     enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.power_stacks == {ENERGY_UP.key: 2}
    assert played.extra_energy_per_turn == 2
    assert played.energy == state.energy
    next_turn = step(played, EndTurn())
    assert next_turn.energy == state.max_energy + 2


def test_energy_up_power_encodes_recharge_effect():
    tokens = mechanic_tokens(ENERGY_UP)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(ENERGY_UP).shape == (16,)
