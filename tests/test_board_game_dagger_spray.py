from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAGGER_SPRAY


def test_dagger_spray_hits_all_enemies_twice():
    state = new_game(deck=(DAGGER_SPRAY.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)


def test_upgraded_dagger_spray_hits_three_times_and_consumes_vulnerable_once():
    upgraded = DAGGER_SPRAY.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (24, 0)
