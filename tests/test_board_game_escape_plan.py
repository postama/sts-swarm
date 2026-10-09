import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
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
