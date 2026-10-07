from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_persistent_draw_bonus_starts_on_following_turn():
    power = CardDefinition("draw_power", 0, (
        Effect(EffectType.GAIN_DRAW_PER_TURN, 1, Target.SELF),
    ), power=True)
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(power.key,), cards={power.key: power, filler.key: filler},
                     hand_size=1, enemy_attack=0)
    state.draw_pile.extend((filler.key, filler.key))
    played = step(state, PlayCard(0))
    assert (played.hand, played.extra_draw_per_turn) == ([], 1)
    next_turn = step(played, EndTurn())
    assert next_turn.hand == [filler.key, filler.key]
    assert next_turn.extra_draw_per_turn == 1
    assert state.extra_draw_per_turn == 0
    assert any(token.effect_type == EffectType.GAIN_DRAW_PER_TURN
               for token in mechanic_tokens(power))
