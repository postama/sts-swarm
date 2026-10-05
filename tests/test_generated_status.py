from spire_rl.game import EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_generated_ethereal_status_is_unplayable_and_purges_at_turn_end():
    status = CardDefinition("status", 0, (), playable=False, ethereal=True,
                            purge_on_exhaust=True)
    producer = CardDefinition("producer", 0, (
        Effect(EffectType.ADD_TO_DISCARD, 1, Target.SELF, card=status),
    ))
    state = new_game(deck=(producer.key,), cards={producer.key: producer}, hand_size=1)
    created = step(state, PlayCard(0))
    assert created.discard_pile == [status.key, producer.key]
    created.hand = [status.key]
    created.discard_pile = []
    assert legal_actions(created) == (EndTurn(),)
    next_turn = step(created, EndTurn())
    assert status.key not in next_turn.hand + next_turn.draw_pile + next_turn.discard_pile
    assert next_turn.exhaust_pile == []
    assert 12 in [token.kind for token in mechanic_tokens(producer)]
