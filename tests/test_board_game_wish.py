import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseCardOption, EffectType, PlayCard, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.wish import CARD, UPGRADED


@pytest.mark.parametrize("card,strength,block,miracles", (
    (CARD, 1, 10, 4), (UPGRADED, 2, 15, 5),
))
def test_wish_offers_three_upgraded_or_base_effects(card, strength, block, miracles):
    assert CARDS[card.key] is card
    assert card.cost == 3 and card.exhaust
    assert len(card.effects[0].options) == 3
    for option_index in range(3):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state = step(state, PlayCard(0))
        assert state.energy == 0
        assert state.exhaust_pile == [card.key]
        assert legal_actions(state) == tuple(ChooseCardOption(i) for i in range(3))
        state = step(state, ChooseCardOption(option_index))
        assert (state.player_strength, state.block, state.miracles) == (
            strength if option_index == 0 else 0,
            block if option_index == 1 else 0,
            miracles if option_index == 2 else 0,
        )
        assert state.pending_card_options == ()


def test_wish_encoder_contains_all_three_options_and_upgrade_magnitudes():
    assert CARD.upgrade is UPGRADED
    assert tuple(option.key for option in CARD.effects[0].options) == (
        "BGBecomeAlmighty", "BGLiveForever", "BGFameAndFortune")
    assert tuple(option.key for option in UPGRADED.effects[0].options) == (
        "BGBecomeAlmighty+", "BGLiveForever+", "BGFameAndFortune+")
    base = mechanic_tokens(CARD)
    upgraded = mechanic_tokens(UPGRADED)
    for tokens in (base, upgraded):
        assert sum(token.kind == 116 for token in tokens) == 3
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == Target.SELF for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.SELF for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_MIRACLES
                   and token.target == Target.SELF for token in tokens)
    assert base != upgraded
    assert SemanticEntityEncoder()(CARD).shape == (64,)
