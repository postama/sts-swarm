from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BODY_SLAM
from spire_rl.game.content.board_game.cards.body_slam import UPGRADED


def test_body_slam_deals_damage_equal_to_current_block():
    state = new_game(deck=(BODY_SLAM.key,), cards={BODY_SLAM.key: BODY_SLAM}, hand_size=1)
    state.block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, result.block) == (26, 2, 4)


def test_upgraded_body_slam_costs_zero():
    assert BODY_SLAM.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.block = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (27, 3)
