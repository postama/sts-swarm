from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CLOTHESLINE
from spire_rl.game.content.board_game.cards.clothesline import UPGRADED


def test_clothesline_damages_and_weakens():
    state = new_game(deck=(CLOTHESLINE.key,), cards={CLOTHESLINE.key: CLOTHESLINE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak, result.energy) == (27, 1, 1)


def test_upgraded_clothesline_deals_four_damage():
    assert CLOTHESLINE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak) == (26, 1)
