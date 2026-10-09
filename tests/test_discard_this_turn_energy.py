from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCard, Effect, EffectType, EndTurn,
                           PlayCard, PotionDefinition, Resource, Target, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CALCULATED_GAMBLE, CARDS as BOARD_CARDS, REFLEX, TACTICIAN


CONDITIONAL = PotionDefinition("discard-refund-test", (
    Effect(EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN, 2, Target.SELF),
))
DISCARD = CardDefinition("discard-test", 0, (
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
))
BULK_DISCARD = CardDefinition("bulk-discard-test", 0, (
    Effect(EffectType.DISCARD_HAND_AND_DRAW, 0, Target.SELF),
))
FILLER = CardDefinition("filler-discard-test", 0, ())
CARDS = {card.key: card for card in (DISCARD, BULK_DISCARD, FILLER)}


def test_energy_refund_requires_discard_this_turn_and_resets_next_turn():
    state = new_game(deck=(), cards=CARDS, potions=(CONDITIONAL, CONDITIONAL),
                     enemy_attack=0)
    state.hand = [DISCARD.key, FILLER.key]
    before = step(state, UsePotion(0))
    assert before.energy == state.energy
    pending = step(before, PlayCard(0))
    after_discard = step(pending, DiscardCard(0))
    assert after_discard.cards_discarded_this_turn == 1
    refunded = step(after_discard, UsePotion(0))
    assert refunded.energy == state.energy + 2
    next_turn = step(refunded, EndTurn())
    assert next_turn.cards_discarded_this_turn == 0


def test_bulk_discard_counts_cards_for_same_condition():
    state = new_game(deck=(), cards=CARDS, potions=(CONDITIONAL,), enemy_attack=0)
    state.hand = [BULK_DISCARD.key, FILLER.key]
    after_bulk = step(state, PlayCard(0))
    assert after_bulk.cards_discarded_this_turn == 1
    assert step(after_bulk, UsePotion(0)).energy == state.energy + 2


def test_calculated_gamble_fires_manual_discard_cards():
    state = new_game(deck=(), cards=BOARD_CARDS, enemy_attack=0)
    state.hand = [CALCULATED_GAMBLE.key, TACTICIAN.key, REFLEX.key]
    state.draw_pile = ["BGStrike_G"] * 4
    after = step(state, PlayCard(0))
    assert after.cards_discarded_this_turn == 2
    assert after.energy == state.energy + 2
    assert TACTICIAN.key in after.exhaust_pile
    assert after.hand == ["BGStrike_G"] * 4


def test_discard_condition_encodes_turn_resource():
    token = next(t for t in mechanic_tokens(CONDITIONAL)
                 if t.effect_type == EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN)
    assert token.resource == Resource.CARDS_DISCARDED_THIS_TURN
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(CONDITIONAL).shape == (16,)
