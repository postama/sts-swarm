from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARNAGE
from spire_rl.game.content.board_game.cards.carnage import UPGRADED


def test_carnage_deals_four_damage_and_is_ethereal():
    state = new_game(deck=(CARNAGE.key,), cards={CARNAGE.key: CARNAGE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (26, 1)
    unplayed = step(state, EndTurn())
    assert unplayed.exhaust_pile == [CARNAGE.key]


def test_upgraded_carnage_deals_six_damage():
    assert CARNAGE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 24
