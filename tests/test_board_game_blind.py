from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BLIND, CARDS


def test_blind_weakens_next_enemy_attack_and_exhausts():
    state = new_game(deck=(BLIND.key,), cards=CARDS, enemy_attack=2, hand_size=1)
    played = step(state, PlayCard(0))
    assert played.enemy_weak == 1
    assert played.exhaust_pile == [BLIND.key]
    result = step(played, EndTurn())
    assert result.player_hp == state.player_hp - 1


def test_upgraded_blind_applies_two_weak():
    upgraded = BLIND.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_weak == 2
