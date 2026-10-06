from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CLEAVE
from spire_rl.game.definitions import Target


def test_cleave_deals_two_to_current_enemy_with_area_target():
    state = new_game(deck=(CLEAVE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)
    assert CLEAVE.effects[0].target == Target.ALL_ENEMIES


def test_upgraded_cleave_deals_three():
    upgraded = CLEAVE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 27
