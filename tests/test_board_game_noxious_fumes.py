from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import NOXIOUS_FUMES
from spire_rl.game.content.board_game.cards.noxious_fumes import UPGRADED
from spire_rl.game.definitions import Target


def test_noxious_fumes_poison_starts_on_next_turn():
    state = new_game(deck=(NOXIOUS_FUMES.key,), cards={NOXIOUS_FUMES.key: NOXIOUS_FUMES},
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.enemy_poison, played.active_powers) == (0, [NOXIOUS_FUMES.key])
    assert step(played, EndTurn()).enemy_poison == 1


def test_upgraded_noxious_fumes_targets_all_enemies():
    assert NOXIOUS_FUMES.upgraded() is UPGRADED
    assert UPGRADED.effects[0].target == Target.ALL_ENEMIES
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.noxious_fumes_single, result.noxious_fumes_area) == (0, 1)
