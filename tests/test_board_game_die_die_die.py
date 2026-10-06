from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import DIE_DIE_DIE
from spire_rl.game.content.board_game.cards.die_die_die import UPGRADED
from spire_rl.game.definitions import Target


def test_die_die_die_damages_all_enemies_and_exhausts():
    assert DIE_DIE_DIE.effects[0].target == Target.ALL_ENEMIES
    state = new_game(deck=(DIE_DIE_DIE.key,), cards={DIE_DIE_DIE.key: DIE_DIE_DIE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.exhaust_pile) == (27, [DIE_DIE_DIE.key])


def test_upgraded_die_die_die_deals_four():
    assert DIE_DIE_DIE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).enemy_hp == 26
