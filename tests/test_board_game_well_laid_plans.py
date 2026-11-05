from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseRetainCards, EffectType, EndTurn,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, OUTMANEUVER, WELL_LAID_PLANS
from spire_rl.game.content.board_game.cards.well_laid_plans import POWER


@pytest.mark.parametrize("card,capacity,chosen", (
    (WELL_LAID_PLANS, 1, (1,)),
    (WELL_LAID_PLANS.upgrade, 2, (0, 1)),
))
def test_well_laid_plans_retains_chosen_cards_at_turn_end(card, capacity, chosen):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, hand_size=1)
    state.hand = [card.key, "BGStrike_G", "BGDefend_G"]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - 1
    assert powered.power_stacks[POWER.key] == capacity
    pending = step(powered, EndTurn())
    assert pending.pending_retain_choice
    assert ChooseRetainCards(chosen) in legal_actions(pending)
    if capacity == 1:
        assert ChooseRetainCards((0, 1)) not in legal_actions(pending)
    retained = step(pending, ChooseRetainCards(chosen))
    assert retained.hand[:len(chosen)] == [pending.hand[index] for index in chosen]
    assert retained.retained_hand_indices == set(range(len(chosen)))
    assert not retained.pending_retain_choice


def test_well_laid_plans_registered_and_encodes_retention_capacity():
    assert CARDS[WELL_LAID_PLANS.key] is WELL_LAID_PLANS
    assert CARDS[WELL_LAID_PLANS.upgrade.key] is WELL_LAID_PLANS.upgrade
    for card, capacity in ((WELL_LAID_PLANS, 1), (WELL_LAID_PLANS.upgrade, 2)):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER and
                   token.amount > 0 for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_CHOSEN_RETAIN and
                   token.resource == Resource.HAND_CARDS for token in tokens)
        assert card.effects[0].amount == capacity


def test_well_laid_plans_copies_stack_optional_retain_beside_innate_retain():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, hand_size=1)
    state.hand = [WELL_LAID_PLANS.key, WELL_LAID_PLANS.key,
                  OUTMANEUVER.key, "BGStrike_G", "BGDefend_G", "BGNeutralize"]
    first = step(state, PlayCard(0))
    both = step(first, PlayCard(0))
    assert both.power_stacks[POWER.key] == 2
    pending = step(both, EndTurn())
    assert ChooseRetainCards((1, 2)) in legal_actions(pending)
    assert ChooseRetainCards((1, 2, 3)) not in legal_actions(pending)
    retained = step(pending, ChooseRetainCards((1, 2)))
    assert retained.hand[:3] == [OUTMANEUVER.key, "BGStrike_G", "BGDefend_G"]
    assert retained.hand[3:] == ["BGNeutralize"]
    assert retained.retained_hand_indices == {0, 1, 2}
    assert retained.power_stacks[POWER.key] == 2

    for card, capacity in ((WELL_LAID_PLANS, 1),
                           (WELL_LAID_PLANS.upgrade, 2)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER and
                   token.amount == log1p(capacity) for token in tokens)
