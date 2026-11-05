from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import BACKFLIP, CARDS


def test_backflip_grants_one_block_and_draws_two():
    state = new_game(deck=(BACKFLIP.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (1, 2, 2)


def test_upgraded_backflip_grants_two_block_and_draws_two():
    upgraded = BACKFLIP.upgraded()
    state = new_game(deck=(upgraded.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (2, 2, 2)


def test_backflip_scales_block_with_dexterity_and_encodes_draw_order():
    for card, block in ((BACKFLIP, 1), (BACKFLIP.upgraded(), 2)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_G", "BGDefend_G"]
        state.player_dexterity = 1
        result = step(state, PlayCard(0))
        assert result.block == block + 1
        assert result.hand == ["BGDefend_G", "BGStrike_G"]
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.GAIN_BLOCK, EffectType.DRAW_CARDS]
        assert [t.resource for t in effects] == [
            Resource.PLAYER_BLOCK, Resource.DRAW_PILE_CARDS]
        assert [t.amount for t in effects] == [log1p(block), log1p(2)]
