"""A power can count down remaining card plays and then block cards."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Resource, Target, UseShiv, legal_actions,
                           new_game, step)
from spire_rl.game.engine import _resolve


BUDGET = PowerDefinition("test-card-play-budget", (), card_play_budget=True,
                         replace_stacks_on_apply=True)
CARD = CardDefinition("test-budget-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
))


def test_card_budget_counts_down_and_blocks_at_zero():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_hp=10)
    state.hand = [CARD.key, CARD.key, CARD.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.PLAYER, power=BUDGET))
    assert PlayCard(0) in legal_actions(state)
    first = step(state, PlayCard(0))
    assert (first.enemy_hp, first.power_stacks[BUDGET.key]) == (9, 1)
    second = step(first, PlayCard(0))
    assert (second.enemy_hp, second.power_stacks[BUDGET.key]) == (8, 0)
    assert BUDGET.key in second.player_power_definitions
    assert PlayCard(0) not in legal_actions(second)


def test_reapplication_replaces_remaining_budget():
    state = new_game(deck=(), cards={CARD.key: CARD})
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.PLAYER, power=BUDGET))
    _resolve(state, Effect(EffectType.APPLY_POWER, 4, Target.PLAYER, power=BUDGET))
    assert state.power_stacks[BUDGET.key] == 4


def test_shiv_surrogate_does_not_spend_card_budget():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_hp=10)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.PLAYER, power=BUDGET))
    _resolve(state, Effect(EffectType.GAIN_SHIV, 1, Target.SELF))
    result = step(state, UseShiv())
    assert result.power_stacks[BUDGET.key] == 1


def test_card_budget_encodes_countdown_and_zero_gate():
    tokens = mechanic_tokens(BUDGET)
    assert any(token.kind == 133 and token.resource == Resource.CARD_PLAYS_REMAINING
               for token in tokens)
    assert any(token.kind == 134 and token.resource == Resource.CARD_PLAYS_REMAINING
               for token in tokens)
    assert SemanticEntityEncoder()(BUDGET).shape == (64,)
