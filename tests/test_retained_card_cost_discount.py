import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Resource, Target, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.engine import _discard_chosen_hand


DISCOUNT = PowerDefinition("deferred_retain_discount", (),
                           retained_card_cost_discount_per_stack=1,
                           defer_stacks_until_end_turn=True)
SOURCE = CardDefinition("discount_source", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DISCOUNT),))
RETAINED = CardDefinition("retained_cost_two", 2, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),), retain=True)


def test_discount_activates_next_turn_and_only_for_retained_copy():
    state = new_game(deck=(), cards={card.key: card for card in (SOURCE, RETAINED)},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [SOURCE.key, RETAINED.key]
    state.draw_pile = [RETAINED.key]
    applied = step(state, PlayCard(0))
    assert applied.pending_power_stacks[DISCOUNT.key] == 1
    assert applied.power_stacks.get(DISCOUNT.key, 0) == 0
    assert applied.clone().pending_power_stacks == applied.pending_power_stacks

    next_turn = step(applied, EndTurn())
    assert next_turn.power_stacks[DISCOUNT.key] == 1
    assert next_turn.pending_power_stacks == {}
    assert next_turn.hand[:2] == [RETAINED.key, RETAINED.key]
    assert next_turn.retained_hand_indices == {0}
    next_turn.energy = 1
    assert PlayCard(0) in legal_actions(next_turn)
    assert PlayCard(1) not in legal_actions(next_turn)
    played = step(next_turn, PlayCard(0))
    assert (played.energy, played.block) == (0, 1)
    assert played.hand[0] == RETAINED.key


def test_discount_power_encodes_energy_and_turn_timing():
    tokens = mechanic_tokens(DISCOUNT)
    assert any(token.kind == 90 and token.trigger == Trigger.END_TURN
               for token in tokens)
    assert any(token.kind == 91 and token.resource == Resource.ENERGY
               and token.amount == math.log1p(1) for token in tokens)


def test_cost_ordered_discard_uses_each_retained_copys_current_cost():
    other = CardDefinition("unretained_cost_one", 1, ())
    state = new_game(deck=(), cards={RETAINED.key: RETAINED, other.key: other},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [RETAINED.key, other.key]
    state.retained_hand_indices = {0}
    state.player_power_definitions[DISCOUNT.key] = DISCOUNT
    state.power_stacks[DISCOUNT.key] = 2
    _discard_chosen_hand(state, (0, 1), sort_by_cost_desc=True)
    assert state.discard_pile == [other.key, RETAINED.key]
