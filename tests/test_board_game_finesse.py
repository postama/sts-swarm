from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FINESSE


def test_finesse_grants_block_draws_and_exhausts():
    state = new_game(deck=(FINESSE.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (1, 3, 1)
    assert result.exhaust_pile == [FINESSE.key]


def test_upgraded_finesse_returns_to_discard_pile():
    upgraded = FINESSE.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.block == 1
    assert result.hand == [upgraded.key]
    assert result.discard_pile == [upgraded.key]
    assert result.exhaust_pile == []


def test_finesse_block_scales_with_dexterity_and_draws_after_block():
    for card in (FINESSE, FINESSE.upgraded()):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_W"]
        state.player_dexterity = 1
        result = step(state, PlayCard(0))
        assert result.block == 2
        assert result.hand == ["BGStrike_W"]
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.GAIN_BLOCK, EffectType.DRAW_CARDS]
        assert [t.resource for t in effects] == [
            Resource.PLAYER_BLOCK, Resource.DRAW_PILE_CARDS]
        assert [t.amount for t in effects] == [log1p(1), log1p(1)]
