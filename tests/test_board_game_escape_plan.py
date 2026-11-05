import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, PlayCard, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, ESCAPE_PLAN


@pytest.mark.parametrize("drawn,base_block,upgraded_block", (
    ("BGDefend_G", 1, 1),
    ("BGStrike_G", 0, 1),
    (None, 0, 1),
))
def test_escape_plan_base_and_upgrade(drawn, base_block, upgraded_block):
    for card, expected_block in ((ESCAPE_PLAN, base_block),
                                 (ESCAPE_PLAN.upgrade, upgraded_block)):
        state = new_game(deck=(), cards=CARDS, enemy_attack=0)
        state.hand = [card.key]
        state.draw_pile = [drawn] if drawn else []
        after = step(state, PlayCard(0))
        assert (after.block, after.hand) == (expected_block,
                                             [drawn] if drawn else [])


def test_escape_plan_is_registered_and_encodes_both_effect_orders():
    assert CARDS[ESCAPE_PLAN.key] is ESCAPE_PLAN
    assert CARDS[ESCAPE_PLAN.upgrade.key] is ESCAPE_PLAN.upgrade
    assert [effect.type for effect in ESCAPE_PLAN.effects] == [
        EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL]
    assert [effect.type for effect in ESCAPE_PLAN.upgrade.effects] == [
        EffectType.GAIN_BLOCK, EffectType.DRAW_CARDS]
    base_tokens = mechanic_tokens(ESCAPE_PLAN)
    upgraded_tokens = mechanic_tokens(ESCAPE_PLAN.upgrade)
    assert any(t.effect_type == EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL
               for t in base_tokens)
    assert [t.effect_type for t in upgraded_tokens if t.effect_type] == [
        EffectType.GAIN_BLOCK, EffectType.DRAW_CARDS]


def test_escape_plan_conditional_block_scales_with_dexterity():
    for card, drawn, expected in ((ESCAPE_PLAN, "BGDefend_G", 2),
                                   (ESCAPE_PLAN, "BGStrike_G", 0),
                                   (ESCAPE_PLAN.upgrade, "BGStrike_G", 2)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.draw_pile = [drawn]
        state.player_dexterity = 1
        result = step(state, PlayCard(0))
        assert (result.block, result.hand, result.energy) == (
            expected, [drawn], state.energy)

    conditional = next(t for t in mechanic_tokens(ESCAPE_PLAN)
                       if t.kind == 5 and
                       t.effect_type == EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL)
    assert conditional.resource == Resource.DRAW_PILE_CARDS
    assert conditional.card_kind == CardKind.SKILL
    assert conditional.amount == log1p(1)
