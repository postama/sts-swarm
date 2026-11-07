import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, PlayCard,
                           PotionDefinition, PutHandCardOnDrawTop, Resource,
                           Target, UsePotion, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, WARCRY
from spire_rl.game.definitions import Effect


@pytest.mark.parametrize("card,draw_count", ((WARCRY, 2), (WARCRY.upgrade, 3)))
def test_warcry_draws_then_moves_selected_card_to_draw_top_and_exhausts(card, draw_count):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.SKILL
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, "BGStrike_R"]
    state.draw_pile = ["BGDefend_R"] * draw_count
    pending = step(state, PlayCard(0))
    assert pending.energy == state.energy
    assert pending.exhaust_pile == [card.key]
    assert pending.hand == ["BGStrike_R"] + ["BGDefend_R"] * draw_count
    assert len(legal_actions(pending)) == draw_count + 1
    assert all(isinstance(action, PutHandCardOnDrawTop)
               for action in legal_actions(pending))
    chosen = step(pending, PutHandCardOnDrawTop(draw_count))
    assert chosen.hand == ["BGStrike_R"] + ["BGDefend_R"] * (draw_count - 1)
    assert chosen.draw_pile == ["BGDefend_R"]
    assert chosen.pending_hand_to_draw_top == 0


def test_warcry_encodes_draw_then_hand_to_draw_transfer():
    for card, draw_count in ((WARCRY, 2), (WARCRY.upgrade, 3)):
        assert CARDS[card.key] is card
        assert card.cost == 0
        assert card.exhaust
        tokens = mechanic_tokens(card)
        effects = [token for token in tokens if token.effect_type]
        assert [effect.effect_type for effect in effects] == [
            EffectType.DRAW_CARDS, EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP]
        assert effects[0].amount == math.log1p(draw_count)
        assert effects[0].resource == Resource.DRAW_PILE_CARDS
        assert effects[1].resource == Resource.HAND_CARDS
        assert effects[1].amount == math.log1p(1)
        assert any(token.kind == 47 and token.resource == Resource.DRAW_PILE_CARDS
                   for token in tokens)


def test_warcry_still_chooses_existing_hand_card_when_draw_pile_is_empty():
    draw = PotionDefinition("draw-one", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(draw,), enemy_attack=0)
    state.hand = [WARCRY.key, "BGStrike_R"]
    pending = step(state, PlayCard(0))
    assert pending.hand == ["BGStrike_R"]
    assert pending.exhaust_pile == [WARCRY.key]
    assert legal_actions(pending) == (PutHandCardOnDrawTop(0),)
    chosen = step(pending, PutHandCardOnDrawTop(0))
    assert chosen.draw_pile == ["BGStrike_R"]
    assert chosen.hand == []
    drawn = step(chosen, UsePotion(0))
    assert drawn.hand == ["BGStrike_R"]
