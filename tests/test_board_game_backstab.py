from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BACKSTAB
from spire_rl.game.content.board_game.cards.backstab import UPGRADED


def test_backstab_bonus_against_full_hp_enemy_then_exhausts():
    state = new_game(deck=(BACKSTAB.key,), cards={BACKSTAB.key: BACKSTAB}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.exhaust_pile, result.energy) == (26, [BACKSTAB.key], 3)


def test_upgraded_backstab_base_damage_four():
    assert BACKSTAB.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.enemy_hp = 29
    assert step(state, PlayCard(0)).enemy_hp == 25
