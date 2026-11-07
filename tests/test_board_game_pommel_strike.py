import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, POMMEL_STRIKE


def test_pommel_strike_deals_two_damage_and_draws_one():
    state = new_game(deck=(POMMEL_STRIKE.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (28, 2, 1)


def test_upgraded_pommel_strike_draws_two_cards():
    upgraded = POMMEL_STRIKE.upgraded()
    state = new_game(deck=(upgraded.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (28, 2, 2)


def test_pommel_strike_encoder_keeps_strike_tag_and_draw_after_damage():
    for card, draw in ((POMMEL_STRIKE, 1), (POMMEL_STRIKE.upgraded(), 2)):
        assert CARDS[card.key] is card
        assert card.strike
        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS]
        assert effects[1].resource == Resource.DRAW_PILE_CARDS
        assert effects[1].amount == math.log1p(draw)
