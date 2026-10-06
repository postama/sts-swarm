from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import PREDATOR, STRIKE_GREEN
from spire_rl.game.content.board_game.cards.predator import UPGRADED


def test_predator_deals_three_and_draws_two():
    cards = {card.key: card for card in (PREDATOR, STRIKE_GREEN)}
    state = new_game(deck=(PREDATOR.key, STRIKE_GREEN.key, STRIKE_GREEN.key),
                     cards=cards, hand_size=1)
    if PREDATOR.key not in state.hand:
        state.hand = [PREDATOR.key]
        state.draw_pile = [STRIKE_GREEN.key, STRIKE_GREEN.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.hand.count(STRIKE_GREEN.key)) == (27, 2)


def test_upgraded_predator_deals_four():
    assert PREDATOR.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 26
