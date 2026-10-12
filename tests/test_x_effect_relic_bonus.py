"""Chemical-X-style bonuses increase X effects without spending extra Energy."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           RelicDefinition, Resource, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import MALAISE, SKEWER
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


BONUS = RelicDefinition("test-chemical-x", (), x_effect_bonus=2)
X_EVOKE = CardDefinition("test-bonus-x-evoke", -1, (
    Effect(EffectType.EVOKE_ORB, 0, Target.CHOSEN_ORB,
           x_amount_per_energy=1),))


def test_relic_bonus_scales_status_amount_without_spending_energy():
    state = new_game(deck=(MALAISE.key,), cards={MALAISE.key: MALAISE},
                     relics=(BONUS,), hand_size=1)
    result = step(state, PlayCard(0, x_energy=0))
    assert (result.enemy_weak, result.enemy_poison, result.energy) == (2, 2, 3)


def test_relic_bonus_scales_repeated_hits():
    state = new_game(deck=(SKEWER.key,), cards={SKEWER.key: SKEWER},
                     relics=(BONUS,), hand_size=1, enemy_hp=10)
    result = step(state, PlayCard(0, x_energy=0))
    assert (result.enemy_hp, result.energy) == (7, 3)


def test_bonus_affects_zero_energy_orb_choice_legality():
    state = new_game(deck=(X_EVOKE.key,), cards={X_EVOKE.key: X_EVOKE},
                     relics=(BONUS,), hand_size=1)
    state.orbs = [LIGHTNING, FROST]
    actions = legal_actions(state)
    assert PlayCard(0, x_energy=0) not in actions
    assert PlayCard(0, 0, 0) in actions
    result = step(state, PlayCard(0, 0, 0))
    assert (result.energy, result.orbs) == (3, [FROST])


def test_relic_bonus_is_numeric_and_cannot_be_negative():
    tokens = mechanic_tokens(BONUS)
    assert any(token.kind == 110 and token.resource == Resource.ENERGY
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
    assert SemanticEntityEncoder()(BONUS).shape == (64,)
    with pytest.raises(ValueError, match="X-effect bonus"):
        RelicDefinition("bad-x-bonus", (), x_effect_bonus=-1)
