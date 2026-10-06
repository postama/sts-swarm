from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, UPPERCUT


def test_uppercut_deals_damage_then_applies_both_debuffs():
    state = new_game(deck=(UPPERCUT.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.enemy_weak) == (27, 1, 1)


def test_upgraded_uppercut_applies_two_vulnerable_and_one_weak():
    upgraded = UPPERCUT.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.enemy_weak) == (27, 2, 1)
