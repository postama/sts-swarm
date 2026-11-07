import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SHRUG_IT_OFF


def test_shrug_it_off_grants_block_and_draws_one():
    state = new_game(deck=(SHRUG_IT_OFF.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (2, 2, 1)


def test_upgraded_shrug_it_off_grants_three_block_and_draws_one():
    upgraded = SHRUG_IT_OFF.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (3, 2, 1)


def test_shrug_it_off_encoder_keeps_block_before_draw_and_upgrade_magnitude():
    for card, block in ((SHRUG_IT_OFF, 2), (SHRUG_IT_OFF.upgraded(), 3)):
        assert CARDS[card.key] is card
        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.GAIN_BLOCK, EffectType.DRAW_CARDS]
        assert effects[0].resource == Resource.PLAYER_BLOCK
        assert effects[0].amount == math.log1p(block)
        assert effects[1].resource == Resource.DRAW_PILE_CARDS
        assert effects[1].amount == math.log1p(1)
