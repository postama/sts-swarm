import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseScryDiscards, Effect,
                           EffectType, IllegalAction, PlayCard, Resource,
                           Target, legal_actions, new_game, step)


SCRY_CARD = CardDefinition("scry_choice_test", 0, (
    Effect(EffectType.SCRY, 3, Target.SELF),
))
FILLERS = tuple(CardDefinition(f"scry_filler_{i}", 0, ()) for i in range(4))
CARDS = {card.key: card for card in (SCRY_CARD, *FILLERS)}


def test_scry_reveals_only_top_cards_and_keeps_remaining_order():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.draw_pile = [card.key for card in FILLERS]
    state.hand = [SCRY_CARD.key]
    pending = step(state, PlayCard(0))
    assert pending.pending_scry_cards == tuple(card.key for card in reversed(FILLERS[1:]))
    assert len(legal_actions(pending)) == 8
    assert all(isinstance(action, ChooseScryDiscards) for action in legal_actions(pending))
    with pytest.raises(IllegalAction):
        step(pending, ChooseScryDiscards((3,)))
    chosen = step(pending, ChooseScryDiscards((0, 2)))
    assert chosen.draw_pile == [FILLERS[0].key, FILLERS[2].key]
    assert chosen.discard_pile == [FILLERS[3].key, FILLERS[1].key, SCRY_CARD.key]
    assert chosen.pending_scry_cards == ()
    assert chosen.cards_discarded_this_turn == 0
    assert pending.draw_pile == [card.key for card in FILLERS]


def test_card_draw_waits_for_scry_choice_and_played_card_stays_out_of_shuffle():
    card = CardDefinition("scry_then_draw_test", 0, (
        Effect(EffectType.SCRY, 2, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ))
    cards = {**CARDS, card.key: card}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [FILLERS[0].key, FILLERS[1].key]
    pending = step(state, PlayCard(0))
    assert pending.hand == []
    assert card.key not in pending.discard_pile
    assert pending.pending_scry_cards == (FILLERS[1].key, FILLERS[0].key)
    resolved = step(pending, ChooseScryDiscards((0, 1)))
    assert len(resolved.hand) == 1
    assert resolved.hand[0] in (FILLERS[0].key, FILLERS[1].key)
    assert resolved.discard_pile[-1] == card.key
    assert resolved.pending_scry_cards == ()


def test_attack_replay_resumes_after_each_scry_choice():
    card = CardDefinition("scry_replayed_attack_test", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.SCRY, 1, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ))
    cards = {**CARDS, card.key: card}
    state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [FILLERS[0].key, FILLERS[1].key]
    state.attack_replays = 1
    first = step(state, PlayCard(0))
    assert (first.enemy_hp, first.hand, first.attacks_played_this_turn) == (9, [], 1)
    second = step(first, ChooseScryDiscards())
    assert (second.enemy_hp, second.hand, second.attacks_played_this_turn) == (
        8, [FILLERS[1].key], 2)
    assert second.pending_scry_cards == (FILLERS[0].key,)
    final = step(second, ChooseScryDiscards())
    assert final.hand == [FILLERS[1].key, FILLERS[0].key]
    assert final.discard_pile == [card.key]


def test_scry_with_empty_pile_finishes_without_choice():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SCRY_CARD.key]
    played = step(state, PlayCard(0))
    assert played.pending_scry_cards == ()
    assert ChooseScryDiscards() not in legal_actions(played)


def test_scry_encoder_exposes_reveal_and_optional_discard():
    tokens = mechanic_tokens(SCRY_CARD)
    assert any(token.effect_type == EffectType.SCRY
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == pytest.approx(math.log1p(3))
               for token in tokens)
    assert any(token.kind == 87 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
    assert any(token.kind == 88 and token.resource == Resource.DISCARD_PILE_CARDS
               for token in tokens)
