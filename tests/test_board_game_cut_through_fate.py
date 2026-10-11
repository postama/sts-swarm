import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseScryDiscards, EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import (CARDS, CUT_THROUGH_FATE,
                                                     DEFEND_WATCHER, STRIKE_WATCHER)


@pytest.mark.parametrize(("card", "damage", "scry_count"), (
    (CUT_THROUGH_FATE, 1, 2),
    (CUT_THROUGH_FATE.upgraded(), 2, 3),
))
def test_cut_through_fate_draws_after_scry_decision(card, damage, scry_count):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [DEFEND_WATCHER.key, STRIKE_WATCHER.key] * 2
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.energy, pending.hand) == (20 - damage, 2, [])
    assert len(pending.pending_scry_cards) == scry_count
    assert card.key not in pending.discard_pile
    chosen = step(pending, ChooseScryDiscards((0,)))
    assert chosen.hand == [pending.pending_scry_cards[1]]
    assert chosen.discard_pile[-1] == card.key
    assert chosen.pending_scry_cards == ()
    assert CARDS[card.key] is card


def test_cut_through_fate_encoder_preserves_damage_scry_draw_order():
    for card, damage, scry_count in (
        (CUT_THROUGH_FATE, 1, 2), (CUT_THROUGH_FATE.upgraded(), 2, 3)
    ):
        tokens = mechanic_tokens(card)
        sequence = [token.effect_type for token in tokens if token.kind == 5]
        assert sequence == [EffectType.DEAL_DAMAGE, EffectType.SCRY,
                            EffectType.DRAW_CARDS]
        assert any(token.effect_type == EffectType.SCRY
                   and token.resource == Resource.DRAW_PILE_CARDS
                   and token.amount == pytest.approx(math.log1p(scry_count))
                   for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.amount == pytest.approx(math.log1p(damage))
                   for token in tokens)
