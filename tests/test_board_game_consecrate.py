from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CONSECRATE
from spire_rl.game.content.board_game.cards.consecrate import UPGRADED
from spire_rl.game.definitions import Target


def test_consecrate_is_free_area_attack():
    assert CONSECRATE.effects[0].target == Target.ALL_ENEMIES
    state = new_game(deck=(CONSECRATE.key,), cards={CONSECRATE.key: CONSECRATE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)


def test_upgraded_consecrate_deals_two():
    assert CONSECRATE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).enemy_hp == 28
