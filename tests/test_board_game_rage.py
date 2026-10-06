from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import RAGE, STRIKE_RED
from spire_rl.game.content.board_game.cards.rage import UPGRADED


def test_rage_grants_one_block_per_attack_remaining_in_hand():
    cards = {card.key: card for card in (RAGE, STRIKE_RED)}
    state = new_game(deck=(RAGE.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    result = step(state, PlayCard(state.hand.index(RAGE.key)))
    assert (result.block, result.energy) == (2, 2)


def test_upgraded_rage_costs_zero():
    assert RAGE.upgraded() is UPGRADED
    cards = {card.key: card for card in (UPGRADED, STRIKE_RED)}
    state = new_game(deck=(UPGRADED.key, STRIKE_RED.key), cards=cards, hand_size=2)
    result = step(state, PlayCard(state.hand.index(UPGRADED.key)))
    assert (result.block, result.energy) == (1, 3)
