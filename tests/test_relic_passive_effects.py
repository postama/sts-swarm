from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import new_game
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, RelicDefinition, Target, Trigger


def test_passive_relic_increases_opening_and_future_hand_size():
    card = CardDefinition("card", 0, ())
    relic = RelicDefinition("ring", (), (Effect(EffectType.INCREASE_HAND_SIZE, 1, Target.SELF),))
    state = new_game(deck=(card.key,) * 5, cards={card.key: card}, hand_size=2,
                     relics=(relic,))
    assert (state.hand_size, len(state.hand), len(state.draw_pile)) == (3, 3, 2)
    assert any(token.trigger == int(Trigger.EQUIP) for token in mechanic_tokens(relic))
