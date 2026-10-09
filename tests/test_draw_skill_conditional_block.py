import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


PLAN = CardDefinition("test-escape-plan", 0, (
    Effect(EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL, 1, Target.SELF),
), card_kind=CardKind.SKILL)
SKILL = CardDefinition("test-skill", 0, (), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("test-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)
CARDS = {card.key: card for card in (PLAN, SKILL, ATTACK)}


@pytest.mark.parametrize("drawn,expected_block", (
    (SKILL.key, 1), (ATTACK.key, 0), (None, 0),
))
def test_drawn_card_kind_controls_block(drawn, expected_block):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [PLAN.key]
    state.draw_pile = [drawn] if drawn else []
    after = step(state, PlayCard(0))
    assert after.block == expected_block
    assert after.hand == ([drawn] if drawn else [])


def test_no_draw_prevents_conditional_block_and_dexterity_scales_gain():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [PLAN.key]
    state.draw_pile = [SKILL.key]
    state.no_draw = True
    after = step(state, PlayCard(0))
    assert (after.block, after.draw_pile) == (0, [SKILL.key])
    state.no_draw = False
    state.player_dexterity = 1
    after_draw = step(state, PlayCard(0))
    assert after_draw.block == 2


def test_conditional_draw_and_block_are_typed_for_encoder():
    token = next(token for token in mechanic_tokens(PLAN)
                 if token.effect_type == EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL)
    assert (token.resource, token.card_kind, token.amount) == (
        Resource.DRAW_PILE_CARDS, CardKind.SKILL, pytest.approx(0.69314718056))
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(PLAN).shape == (16,)
