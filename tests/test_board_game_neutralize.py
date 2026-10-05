from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, NEUTRALIZE


def test_neutralize_reduces_next_enemy_attack():
    state = new_game(deck=(NEUTRALIZE.key,), cards=CARDS,
                     enemy_attack=2, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_weak, played.energy) == (29, 1, 3)
    result = step(played, EndTurn())
    assert (result.player_hp, result.enemy_weak) == (29, 0)


def test_upgraded_neutralize_deals_two_and_applies_weak():
    upgraded = NEUTRALIZE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak) == (28, 1)
