import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseScryDiscards, EffectType, Resource, UseRelic,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_WATCHER
from spire_rl.game.content.board_game.relics import GOLDEN_EYE, RELICS


def test_golden_eye_scries_three_once_per_combat():
    state = new_game(deck=(), cards=CARDS, relics=(GOLDEN_EYE,), enemy_attack=0)
    state.draw_pile = [STRIKE_WATCHER.key] * 4
    assert RELICS[GOLDEN_EYE.key] is GOLDEN_EYE
    assert UseRelic(0) in legal_actions(state)
    pending = step(state, UseRelic(0))
    assert (pending.relic_uses, len(pending.pending_scry_cards)) == ([1], 3)
    chosen = step(pending, ChooseScryDiscards((0, 2)))
    assert (len(chosen.draw_pile), len(chosen.discard_pile)) == (2, 2)
    assert UseRelic(0) not in legal_actions(chosen)


def test_golden_eye_encoder_exposes_scry_amount_and_use_limit():
    tokens = mechanic_tokens(GOLDEN_EYE)
    assert any(token.effect_type == EffectType.SCRY
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == pytest.approx(math.log1p(3)) for token in tokens)
    assert any(token.kind == 29 and token.amount == pytest.approx(math.log1p(1))
               for token in tokens)


def test_golden_eye_scry_keeps_unselected_cards_in_draw_order():
    cards = tuple(CardDefinition(f"eye-card-{index}", 0, ()) for index in range(4))
    state = new_game(deck=(), cards={card.key: card for card in cards},
                     relics=(GOLDEN_EYE,), enemy_attack=0)
    state.draw_pile = [card.key for card in cards]
    pending = step(state, UseRelic(0))
    assert pending.pending_scry_cards == (cards[3].key, cards[2].key, cards[1].key)
    kept = step(pending, ChooseScryDiscards((1,)))
    assert kept.draw_pile == [cards[0].key, cards[1].key, cards[3].key]
    assert kept.discard_pile == [cards[2].key]
    assert UseRelic(0) not in legal_actions(kept)
