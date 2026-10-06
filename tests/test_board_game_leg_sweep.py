from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, LEG_SWEEP


def test_leg_sweep_blocks_and_weakens_enemy():
    state = new_game(deck=(LEG_SWEEP.key,), cards=CARDS,
                     enemy_attack=5, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.block, played.enemy_weak, played.energy) == (3, 1, 1)
    result = step(played, EndTurn())
    assert result.player_hp == state.player_hp - 1


def test_upgraded_leg_sweep_grants_four_block():
    upgraded = LEG_SWEEP.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.enemy_weak) == (4, 1)
