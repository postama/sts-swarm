from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SWEEPING_BEAM
from spire_rl.game.definitions import Target


def test_sweeping_beam_deals_area_damage_and_draws_one():
    state = new_game(deck=(SWEEPING_BEAM.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (29, 2, 1)
    assert SWEEPING_BEAM.effects[0].target == Target.ALL_ENEMIES


def test_upgraded_sweeping_beam_deals_two_and_draws_one():
    upgraded = SWEEPING_BEAM.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, len(result.hand)) == (28, 1)
