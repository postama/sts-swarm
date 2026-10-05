from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, POMMEL_STRIKE


def test_pommel_strike_deals_two_damage_and_draws_one():
    state = new_game(deck=(POMMEL_STRIKE.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (28, 2, 1)


def test_upgraded_pommel_strike_draws_two_cards():
    upgraded = POMMEL_STRIKE.upgraded()
    state = new_game(deck=(upgraded.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (28, 2, 2)
