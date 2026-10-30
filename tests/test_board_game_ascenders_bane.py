import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseEnemyTarget, EndTurn, PlayCard, Resource,
                           legal_actions, new_game, new_run, remove_deck_card,
                           step)
from spire_rl.game.content.board_game.cards import ASCENDERS_BANE, BERSERK, CARDS


def test_ascenders_bane_ends_in_exhaust_and_triggers_berserk():
    assert CARDS[ASCENDERS_BANE.key] is ASCENDERS_BANE
    tokens = mechanic_tokens(ASCENDERS_BANE)
    assert any(token.card_kind == CardKind.CURSE for token in tokens)
    assert any(token.kind == 9 for token in tokens)  # Ethereal.
    assert any(token.kind == 10 for token in tokens)  # Unplayable.
    cards = {card.key: card for card in (ASCENDERS_BANE, BERSERK)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=2,
                     enemy_attack=0, enemy_hp=10)
    assert PlayCard(state.hand.index(ASCENDERS_BANE.key)) not in legal_actions(state)
    berserk = step(state, PlayCard(state.hand.index(BERSERK.key)))
    pending = step(berserk, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert pending.turn == 1
    after = step(pending, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.exhaust_pile) == (9, [ASCENDERS_BANE.key])
    assert ASCENDERS_BANE.key not in after.hand + after.draw_pile + after.discard_pile


def test_berserk_exhaust_choice_can_defeat_enemy_before_its_turn():
    cards = {card.key: card for card in (ASCENDERS_BANE, BERSERK)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=2,
                     enemy_attack=3, enemy_hp=1, player_hp=10)
    berserk = step(state, PlayCard(state.hand.index(BERSERK.key)))
    pending = step(berserk, EndTurn())
    assert (pending.enemy_hp, pending.player_hp) == (1, 10)
    won = step(pending, ChooseEnemyTarget(0))
    assert (won.enemy_hp, won.player_hp, won.winner) == (0, 10, "player")


def test_ascenders_bane_is_not_purgeable_or_transformable():
    state = new_run((ASCENDERS_BANE.key,),
                    {ASCENDERS_BANE.key: ASCENDERS_BANE}, player_hp=10)
    with pytest.raises(ValueError, match="cannot be removed"):
        remove_deck_card(state, 0)
    assert any(token.kind == 153 and token.resource == Resource.MASTER_DECK_CARDS
               for token in mechanic_tokens(ASCENDERS_BANE))
