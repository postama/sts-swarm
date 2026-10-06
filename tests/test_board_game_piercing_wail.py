from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PIERCING_WAIL
from spire_rl.game.definitions import Target


def test_piercing_wail_blocks_weakens_all_enemies_and_exhausts():
    state = new_game(deck=(PIERCING_WAIL.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.enemy_weak, result.energy) == (1, 1, 2)
    assert PIERCING_WAIL.effects[1].target == Target.ALL_ENEMIES
    assert result.exhaust_pile == [PIERCING_WAIL.key]


def test_upgraded_piercing_wail_grants_three_block():
    upgraded = PIERCING_WAIL.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.enemy_weak) == (3, 1)
