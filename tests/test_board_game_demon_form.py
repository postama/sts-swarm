from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import DEMON_FORM
from spire_rl.game.content.board_game.cards.demon_form import UPGRADED


def test_demon_form_grants_one_strength_on_later_turns():
    state = new_game(deck=(DEMON_FORM.key,), cards={DEMON_FORM.key: DEMON_FORM},
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.energy, played.player_strength, played.active_powers) == (
        0, 0, [DEMON_FORM.key]
    )
    result = step(played, EndTurn())
    assert (result.player_strength, result.player_demon_form) == (1, 1)


def test_upgraded_demon_form_costs_two():
    assert DEMON_FORM.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.player_demon_form) == (1, 1)
