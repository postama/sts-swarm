from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCards, Effect, EffectType,
                           PlayCard, PotionDefinition, PowerDefinition, Target,
                           Trigger, TriggeredEffect, UsePotion, new_game, step)


POWER = PowerDefinition("discard-action-test", (), (
    TriggeredEffect(Trigger.DISCARD_ACTION, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
APPLY = PotionDefinition("apply-discard-action-test", (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
))
DISCARD_TWO = CardDefinition("discard-two-action-test", 0, (
    Effect(EffectType.DISCARD_CHOSEN_HAND, 2, Target.SELF),
))
BULK = CardDefinition("bulk-discard-action-test", 0, (
    Effect(EffectType.DISCARD_HAND_AND_DRAW, 0, Target.SELF),
))
FILLER = CardDefinition("discard-action-filler", 0, ())
CARDS = {card.key: card for card in (DISCARD_TWO, BULK, FILLER)}


def test_two_card_discard_action_triggers_once_and_scales_with_power_stacks():
    state = new_game(deck=(), cards=CARDS, potions=(APPLY,), enemy_attack=0)
    state.hand = [DISCARD_TWO.key, FILLER.key, FILLER.key]
    powered = step(state, UsePotion(0))
    pending = step(powered, PlayCard(0))
    after = step(pending, DiscardCards((0, 1)))
    assert (after.block, after.cards_discarded_this_turn) == (2, 2)


def test_bulk_discard_is_distinct_from_discard_action():
    state = new_game(deck=(), cards=CARDS, potions=(APPLY,), enemy_attack=0)
    state.hand = [BULK.key, FILLER.key]
    powered = step(state, UsePotion(0))
    after = step(powered, PlayCard(0))
    assert (after.block, after.cards_discarded_this_turn) == (0, 1)


def test_discard_action_trigger_is_semantic_token():
    assert any(token.trigger == Trigger.DISCARD_ACTION for token in mechanic_tokens(POWER))
