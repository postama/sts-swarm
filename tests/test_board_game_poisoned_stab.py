from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import POISONED_STAB
from spire_rl.game.content.board_game.cards.poisoned_stab import UPGRADED


def test_poisoned_stab_damages_applies_poison_and_exhausts():
    state = new_game(deck=(POISONED_STAB.key,), cards={POISONED_STAB.key: POISONED_STAB}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_poison, played.exhaust_pile) == (29, 1, [POISONED_STAB.key])
    assert step(played, EndTurn()).enemy_hp == 28


def test_upgraded_poisoned_stab_applies_two_poison():
    assert POISONED_STAB.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_poison) == (29, 2)
