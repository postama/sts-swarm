from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import BLACK_BLOOD


def test_boss_relic_is_not_eligible_as_event_payment():
    assert BLACK_BLOOD.usable_as_payment is False


def test_black_blood_heals_two_on_victory_without_exceeding_max_hp():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(BLACK_BLOOD,), enemy_hp=1,
                     player_hp=3, player_max_hp=4, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp) == ("player", 4)
