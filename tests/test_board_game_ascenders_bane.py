import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EndTurn, PlayCard, Resource, legal_actions,
                           new_game, new_run, remove_deck_card, step)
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


def test_ascenders_bane_is_not_purgeable_or_transformable():
    state = new_run((ASCENDERS_BANE.key,),
                    {ASCENDERS_BANE.key: ASCENDERS_BANE}, player_hp=10)
    with pytest.raises(ValueError, match="cannot be removed"):
        remove_deck_card(state, 0)
    assert any(token.kind == 153 and token.resource == Resource.MASTER_DECK_CARDS
               for token in mechanic_tokens(ASCENDERS_BANE))
