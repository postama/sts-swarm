import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, new_game, step)


SIGNED = PowerDefinition("signed-fixture", (
    Effect(EffectType.GAIN_ORB_PASSIVE_BONUS, 1, Target.SELF),
), min_stacks=-3, max_stacks=3)


def _apply(state, amount):
    card = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, amount, Target.SELF, power=SIGNED),))
    state.cards[card.key] = card
    state.hand = [card.key]
    return step(state, PlayCard(0))


def test_signed_power_stacks_clamp_both_ends_and_remove_at_zero():
    state = new_game(deck=(), enemy_attack=0)
    negative = _apply(state, -5)
    assert negative.power_stacks[SIGNED.key] == -3
    assert negative.orb_passive_bonus == -3

    positive = _apply(negative, 10)
    assert positive.power_stacks[SIGNED.key] == 3
    assert positive.orb_passive_bonus == 3

    removed = _apply(positive, -3)
    assert SIGNED.key not in removed.power_stacks
    assert SIGNED.key not in removed.player_power_definitions
    assert removed.orb_passive_bonus == 0


def test_signed_power_encoder_exposes_both_bounds():
    tokens = mechanic_tokens(SIGNED)
    assert any(token.kind == 29 and token.amount == pytest.approx(math.log1p(3))
               for token in tokens)
    assert any(token.kind == 302 and token.amount == pytest.approx(-math.log1p(3))
               for token in tokens)
    decrease = CardDefinition("decrease", 0, (
        Effect(EffectType.APPLY_POWER, -2, Target.SELF, power=SIGNED),))
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == pytest.approx(-math.log1p(2))
               for token in mechanic_tokens(decrease))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(SIGNED).shape == (16,)
