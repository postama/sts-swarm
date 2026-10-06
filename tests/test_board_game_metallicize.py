from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import METALLICIZE
from spire_rl.game.content.board_game.cards.metallicize import UPGRADED


def test_metallicize_grants_one_block_each_turn():
    state = new_game(deck=(METALLICIZE.key,), cards={METALLICIZE.key: METALLICIZE},
                     hand_size=1, enemy_attack=2)
    played = step(state, PlayCard(0))
    assert (played.player_metallicize, played.active_powers) == (1, [METALLICIZE.key])
    next_turn = step(played, EndTurn())
    assert next_turn.player_hp == 29
    later = step(next_turn, EndTurn())
    assert later.player_hp == 28


def test_upgraded_metallicize_costs_zero():
    assert METALLICIZE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.player_metallicize) == (3, 1)
