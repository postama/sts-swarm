from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import FTL
from spire_rl.game.content.board_game.cards.ftl import UPGRADED
from spire_rl.game.definitions import CardDefinition


def test_ftl_draws_when_first_card_played_and_damages_enemy():
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(FTL.key,), cards={FTL.key: FTL, filler.key: filler},
                     hand_size=1, enemy_hp=20)
    state.draw_pile.append(filler.key)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.hand, result.cards_played_this_turn) == (
        19, [filler.key], 1
    )


def test_ftl_does_not_draw_after_another_card_and_upgrade_damages_twice_as_much():
    assert FTL.upgraded() is UPGRADED
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED,
                                                 filler.key: filler},
                     hand_size=1, enemy_hp=20)
    state.hand.append(filler.key)
    state.draw_pile.append(filler.key)
    first = step(state, PlayCard(state.hand.index(filler.key)))
    result = step(first, PlayCard(first.hand.index(UPGRADED.key)))
    assert (result.enemy_hp, result.hand, result.draw_pile) == (
        18, [], [filler.key]
    )
