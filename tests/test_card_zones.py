from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition
from spire_rl.encoding.entity_encoder import mechanic_tokens


def test_exhausted_card_does_not_return_to_discard_or_draw():
    card = CardDefinition("exhausting", 0, (), exhaust=True)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    result = step(state, PlayCard(0))
    result = step(result, EndTurn())
    assert result.exhaust_pile == [card.key]
    assert result.discard_pile == result.draw_pile == result.hand == []


def test_retained_card_stays_in_hand_between_turns():
    card = CardDefinition("retained", 0, (), retain=True)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    result = step(state, EndTurn())
    assert result.hand == [card.key]
    assert result.discard_pile == []
    assert [token.kind for token in mechanic_tokens(card)][-1] == 8
