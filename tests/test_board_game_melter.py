from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import MELTER
from spire_rl.game.content.board_game.cards.melter import UPGRADED


def test_melter_removes_block_before_attacking():
    state = new_game(deck=(MELTER.key,), cards={MELTER.key: MELTER}, hand_size=1)
    state.enemy_block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp, result.energy) == (0, state.enemy_hp - 2, 2)


def test_upgraded_melter_deals_three_damage():
    assert MELTER.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.enemy_block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, state.enemy_hp - 3)
