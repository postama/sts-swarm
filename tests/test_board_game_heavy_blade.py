from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import HEAVY_BLADE
from spire_rl.game.content.board_game.cards.heavy_blade import UPGRADED


def test_heavy_blade_triples_strength_bonus():
    state = new_game(deck=(HEAVY_BLADE.key,), cards={HEAVY_BLADE.key: HEAVY_BLADE}, hand_size=1)
    state.player_strength = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (21, 1)


def test_upgraded_heavy_blade_quintuples_strength_bonus():
    assert HEAVY_BLADE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.player_strength = 2
    assert step(state, PlayCard(0)).enemy_hp == 17
