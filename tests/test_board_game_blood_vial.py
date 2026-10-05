from spire_rl.game import new_game
from spire_rl.game.content.board_game.relics import BLOOD_VIAL


def test_blood_vial_heals_one_at_combat_start_without_overhealing():
    state = new_game(deck=("strike",), relics=(BLOOD_VIAL,),
                     player_hp=28, player_max_hp=30)
    assert state.player_hp == 29
    state = new_game(deck=("strike",), relics=(BLOOD_VIAL,),
                     player_hp=30, player_max_hp=30)
    assert state.player_hp == 30
