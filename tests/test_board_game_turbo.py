import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAZED, TURBO


def test_turbo_gains_two_energy_adds_dazed_and_exhausts():
    state = new_game(deck=(TURBO.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 5
    assert result.discard_pile == [DAZED.key]
    assert result.exhaust_pile == [TURBO.key]


def test_upgraded_turbo_gains_three_energy():
    upgraded = TURBO.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.energy == 6
    assert result.discard_pile == [DAZED.key]
    assert result.exhaust_pile == [upgraded.key]


def test_turbo_encoder_orders_energy_before_dazed_discard():
    for card, energy in ((TURBO, 2), (TURBO.upgraded(), 3)):
        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.GAIN_ENERGY, EffectType.ADD_TO_DISCARD]
        assert effects[0].resource == Resource.ENERGY
        assert effects[0].amount == math.log1p(energy)
        assert card.effects[1].card is DAZED
        assert card.exhaust
