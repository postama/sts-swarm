import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, PlayCard, Resource, Stance,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, DEFEND_WATCHER,
                                                     SIGNATURE_MOVE, STRIKE_WATCHER)


@pytest.mark.parametrize(("card", "damage"), (
    (SIGNATURE_MOVE, 6), (SIGNATURE_MOVE.upgraded(), 8),
))
def test_signature_move_plays_beside_skill_and_deals_one_hit(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=12, enemy_attack=0)
    state.hand = [card.key, DEFEND_WATCHER.key]
    assert PlayCard(0) in legal_actions(state)
    state.stance = Stance.WRATH
    state.player_strength = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.energy) == (12 - damage - 2, 1)


def test_signature_move_cannot_play_beside_any_other_attack():
    state = new_game(deck=(), cards=CARDS, enemy_hp=12, enemy_attack=0)
    state.hand = [SIGNATURE_MOVE.key, STRIKE_WATCHER.key]
    assert PlayCard(0) not in legal_actions(state)
    state.hand = [SIGNATURE_MOVE.key, SIGNATURE_MOVE.key]
    assert PlayCard(0) not in legal_actions(state)
    assert PlayCard(1) not in legal_actions(state)


def test_signature_move_variants_encode_attack_hand_constraint():
    for card, damage in ((SIGNATURE_MOVE, 6),
                         (SIGNATURE_MOVE.upgraded(), 8)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 79 and token.resource == Resource.HAND_CARDS
                   and token.card_kind == CardKind.ATTACK for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.amount == math.log1p(damage)
                   for token in tokens)
