import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, RelicDefinition,
                           Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, WREATH_OF_FLAME


@pytest.mark.parametrize(("card", "exhaust"), (
    (WREATH_OF_FLAME, True), (WREATH_OF_FLAME.upgraded(), False),
))
def test_wreath_of_flame_spends_x_for_temporary_strength(card, exhaust):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.energy = 1
    state.miracles = 2
    assert PlayCard(0, x_energy=3) in legal_actions(state)
    played = step(state, PlayCard(0, x_energy=3))
    assert (played.energy, played.miracles, played.player_strength,
            played.temporary_strength) == (0, 0, 3, 3)
    assert (card.key in played.exhaust_pile) is exhaust
    expired = step(played, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (0, 0)


def test_wreath_of_flame_respects_strength_cap_and_zero_x():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [WREATH_OF_FLAME.key]
    state.player_strength = 7
    played = step(state, PlayCard(0, x_energy=3))
    assert (played.player_strength, played.temporary_strength) == (8, 1)
    state.hand = [WREATH_OF_FLAME.key]
    state.energy = 0
    zero = step(state, PlayCard(0, x_energy=0))
    assert (zero.player_strength, zero.temporary_strength) == (7, 0)


def test_wreath_of_flame_temp_strength_applies_to_attack_then_expires():
    bonus = RelicDefinition("x-effect-bonus-fixture", (), x_effect_bonus=2)
    state = new_game(deck=(), cards=CARDS, relics=(bonus,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = [WREATH_OF_FLAME.key, "BGStrike_W"]
    boosted = step(state, PlayCard(0, x_energy=0))
    assert (boosted.energy, boosted.player_strength, boosted.temporary_strength) == (3, 2, 2)
    attacked = step(boosted, PlayCard(0))
    assert attacked.enemy_hp == 7
    expired = step(attacked, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (0, 0)


def test_wreath_of_flame_encoder_exposes_x_temporary_strength():
    for card in (WREATH_OF_FLAME, WREATH_OF_FLAME.upgraded()):
        assert CARDS[card.key] is card
        assert any(token.effect_type == EffectType.GAIN_TEMP_STRENGTH
                   and token.resource == Resource.PLAYER_STRENGTH
                   and token.x_amount_per_energy == pytest.approx(math.log1p(1))
                   for token in mechanic_tokens(card))
