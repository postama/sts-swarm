from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_prevent_draw_stops_later_draws_and_clears_next_turn():
    lock = CardDefinition("lock", 0, (Effect(EffectType.PREVENT_DRAW, 1, Target.SELF),))
    draw = CardDefinition("draw", 0, (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
    cards = {card.key: card for card in (lock, draw)}
    state = new_game(deck=("lock", "draw", "draw"), cards=cards, hand_size=2)
    state.hand = ["lock", "draw"]
    state.draw_pile = ["draw"]
    locked = step(state, PlayCard(0))
    blocked = step(locked, PlayCard(0))
    assert blocked.no_draw
    assert blocked.hand == []
    assert blocked.draw_pile == ["draw"]
    next_turn = step(blocked, EndTurn())
    assert not next_turn.no_draw
    assert len(next_turn.hand) == 2
