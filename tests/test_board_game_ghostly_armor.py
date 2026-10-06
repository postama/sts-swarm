from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import GHOSTLY_ARMOR
from spire_rl.game.content.board_game.cards.ghostly_armor import UPGRADED


def test_ghostly_armor_blocks_two_or_exhausts_if_unplayed():
    state = new_game(deck=(GHOSTLY_ARMOR.key,),
                     cards={GHOSTLY_ARMOR.key: GHOSTLY_ARMOR}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.block, played.energy) == (2, 2)
    unplayed = step(state, EndTurn())
    assert unplayed.exhaust_pile == [GHOSTLY_ARMOR.key]


def test_upgraded_ghostly_armor_blocks_three():
    assert GHOSTLY_ARMOR.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.block == 3
