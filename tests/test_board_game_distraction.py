import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, PlayCard, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import BEAM_CELL, BLIND, CARDS, DISTRACTION
from spire_rl.game.content.board_game.powers import DISTRACTION as DISTRACTION_POWER


@pytest.mark.parametrize("card,cost", (
    (DISTRACTION, 2), (DISTRACTION.upgrade, 1),
))
def test_distraction_card_blocks_once_for_multiple_debuffs(card, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, BLIND.key, BEAM_CELL.upgrade.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - cost
    assert powered.power_stacks[DISTRACTION_POWER.key] == 2
    first = step(powered, PlayCard(0))
    second = step(first, PlayCard(0))
    assert (first.block, second.block) == (2, 2)
    assert second.enemy_weak == 1
    assert second.enemy_vulnerable == 1


def test_distraction_card_registered_and_encodes_power_rule():
    assert CARDS[DISTRACTION.key] is DISTRACTION
    assert CARDS[DISTRACTION.upgrade.key] is DISTRACTION.upgrade
    for card in (DISTRACTION, DISTRACTION.upgrade):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.ENEMY_DEBUFF_TOKENS_APPLIED for token in tokens)


def test_distraction_upgrade_changes_cost_but_keeps_two_block_power():
    for card, cost in ((DISTRACTION, 2), (DISTRACTION.upgrade, 1)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        result = step(state, PlayCard(0))
        assert result.energy == state.energy - cost
        assert result.power_stacks[DISTRACTION_POWER.key] == 2
        assert card.key in result.active_powers

        effect = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and token.effect_type == EffectType.APPLY_POWER)
        assert effect.target == Target.SELF
        assert effect.amount == log1p(2)
