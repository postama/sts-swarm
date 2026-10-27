import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, OFFERING


def test_offering_loses_hp_gains_energy_draws_and_exhausts():
    state = new_game(deck=(OFFERING.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.energy, len(result.hand)) == (29, 5, 3)
    assert result.exhaust_pile == [OFFERING.key]


def test_upgraded_offering_draws_five():
    upgraded = OFFERING.upgraded()
    state = new_game(deck=(upgraded.key,) * 6, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.energy, len(result.hand)) == (29, 5, 5)
    assert result.exhaust_pile == [upgraded.key]


def test_offering_hp_cost_bypasses_block():
    state = new_game(deck=(OFFERING.key,) * 4, cards=CARDS, hand_size=1)
    state.block = 5
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.block, result.energy) == (29, 5, 5)


def test_offering_model_inputs_preserve_order_and_resource_types():
    for card, draw_count in ((OFFERING, 3), (OFFERING.upgraded(), 5)):
        assert [effect.type for effect in card.effects] == [
            EffectType.LOSE_HP, EffectType.GAIN_ENERGY, EffectType.DRAW_CARDS]
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.LOSE_HP
                   and token.target == Target.SELF
                   and token.resource == Resource.PLAYER_HP
                   and token.amount == math.log1p(1) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ENERGY
                   and token.resource == Resource.ENERGY
                   and token.amount == math.log1p(2) for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_CARDS
                   and token.resource == Resource.DRAW_PILE_CARDS
                   and token.amount == math.log1p(draw_count) for token in tokens)
