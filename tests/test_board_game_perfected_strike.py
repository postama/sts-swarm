from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import PERFECTED_STRIKE, STRIKE_RED
from spire_rl.game.content.board_game.cards.perfected_strike import UPGRADED


def test_perfected_strike_counts_other_strikes_in_hand():
    cards = {card.key: card for card in (PERFECTED_STRIKE, STRIKE_RED)}
    state = new_game(deck=(PERFECTED_STRIKE.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    result = step(state, PlayCard(state.hand.index(PERFECTED_STRIKE.key)))
    assert (result.enemy_hp, result.energy) == (25, 1)


def test_upgraded_perfected_strike_gains_two_per_strike():
    assert PERFECTED_STRIKE.upgraded() is UPGRADED
    cards = {card.key: card for card in (UPGRADED, STRIKE_RED)}
    state = new_game(deck=(UPGRADED.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    result = step(state, PlayCard(state.hand.index(UPGRADED.key)))
    assert result.enemy_hp == 23
