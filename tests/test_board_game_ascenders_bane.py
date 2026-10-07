from spire_rl.game import EndTurn, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import ASCENDERS_BANE, BERSERK, CARDS


def test_ascenders_bane_ends_in_exhaust_and_triggers_berserk():
    assert CARDS[ASCENDERS_BANE.key] is ASCENDERS_BANE
    cards = {card.key: card for card in (ASCENDERS_BANE, BERSERK)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=2,
                     enemy_attack=0, enemy_hp=10)
    assert PlayCard(state.hand.index(ASCENDERS_BANE.key)) not in legal_actions(state)
    berserk = step(state, PlayCard(state.hand.index(BERSERK.key)))
    after = step(berserk, EndTurn())
    assert (after.enemy_hp, after.exhaust_pile) == (9, [ASCENDERS_BANE.key])
    assert ASCENDERS_BANE.key not in after.hand + after.draw_pile + after.discard_pile
