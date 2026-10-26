from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BATTLE_TRANCE, BULLET_TIME, CARDS


def test_battle_trance_draws_three_then_prevents_further_draws():
    state = new_game(deck=(BATTLE_TRANCE.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand), result.no_draw) == (3, 3, True)


def test_upgraded_battle_trance_draws_four():
    upgraded = BATTLE_TRANCE.upgraded()
    state = new_game(deck=(upgraded.key,) * 5, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (len(result.hand), result.no_draw) == (4, True)


def test_battle_trance_cannot_draw_after_bullet_time_applies_no_draw():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BULLET_TIME.key, BATTLE_TRANCE.key]
    state.draw_pile = [BATTLE_TRANCE.key]

    after_bullet_time = step(state, PlayCard(0))
    assert after_bullet_time.no_draw
    after_trance = step(after_bullet_time, PlayCard(0))

    assert after_trance.hand == []
    assert after_trance.draw_pile == [BATTLE_TRANCE.key]
    assert after_trance.no_draw
