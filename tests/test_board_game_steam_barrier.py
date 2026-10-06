from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import STEAM_BARRIER, STRIKE_RED
from spire_rl.game.content.board_game.cards.steam_barrier import UPGRADED
from spire_rl.game.definitions import CardDefinition


def test_steam_barrier_bonus_uses_top_discard_card_cost():
    cards = {card.key: card for card in (STEAM_BARRIER, STRIKE_RED)}
    state = new_game(deck=(STEAM_BARRIER.key,), cards=cards, hand_size=1)
    state.discard_pile = [STRIKE_RED.key]
    assert step(state, PlayCard(0)).block == 1
    state.cards["free"] = CardDefinition("free", 0, ())
    state.discard_pile = ["free"]
    assert step(state, PlayCard(0)).block == 2


def test_upgraded_steam_barrier_base_block_is_two():
    assert STEAM_BARRIER.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).block == 2
