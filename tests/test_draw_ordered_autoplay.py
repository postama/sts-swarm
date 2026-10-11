import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseAutoplayOrder, ChooseScryDiscards,
                           Effect, EffectType, PlayQueuedCard, PotionDefinition,
                           Resource, Target, UsePotion, legal_actions, new_game, step)


POTION = PotionDefinition("draw_three_play", (
    Effect(EffectType.DRAW_AND_QUEUE_PLAY, 3, Target.SELF),))
FIRST = CardDefinition("first_attack", 2, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
SECOND = CardDefinition("second_attack", 1, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),))
BLOCK = CardDefinition("block_skill", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
UNPLAYABLE = CardDefinition("unplayable_status", 0, (), playable=False)
SCRY = CardDefinition("queued_scry", 0, (Effect(EffectType.SCRY, 1, Target.SELF),))
X_CARD = CardDefinition("queued_x", -1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
           x_repeat_per_energy=1, x_bonus_repeats=1),), min_x_energy=1)
EXHAUST_DRAW = CardDefinition("exhaust_draw", 0, (
    Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF,
           exhaust_queued_played=True),))
POWER = CardDefinition("queued_power", 0, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
                       power=True)
CARDS = {card.key: card for card in (FIRST, SECOND, BLOCK, UNPLAYABLE, SCRY,
                                      X_CARD, EXHAUST_DRAW, POWER)}


def test_drawn_cards_play_in_selected_order_without_energy_cost():
    state = new_game(deck=(), cards=CARDS, potions=(POTION,), enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [BLOCK.key, SECOND.key, FIRST.key]
    pending = step(state, UsePotion(0))
    assert pending.pending_autoplay_cards == (FIRST.key, SECOND.key, BLOCK.key)
    assert len(legal_actions(pending)) == 6
    chosen = step(pending, ChooseAutoplayOrder((2, 0, 1)))
    assert chosen.autoplay_queue == (BLOCK.key, FIRST.key, SECOND.key)
    for _ in range(3):
        chosen = step(chosen, PlayQueuedCard())
    assert (chosen.enemy_hp, chosen.block, chosen.energy) == (15, 2, 3)
    assert (chosen.cards_played_this_turn, chosen.attacks_played_this_turn) == (3, 2)
    assert chosen.hand == []
    assert chosen.discard_pile == [BLOCK.key, FIRST.key, SECOND.key]


def test_unplayable_drawn_card_goes_to_discard_without_counting_as_played():
    one = PotionDefinition("draw_one_play", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(one,), enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [UNPLAYABLE.key]
    pending = step(state, UsePotion(0))
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert played.discard_pile == [UNPLAYABLE.key]
    assert played.cards_played_this_turn == 0


def test_queued_play_waits_for_scry_then_resumes_next_card():
    two = PotionDefinition("draw_two_play", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 2, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(two,), enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [BLOCK.key, FIRST.key, SCRY.key]
    chosen = step(step(state, UsePotion(0)), ChooseAutoplayOrder((0, 1)))
    scried = step(chosen, PlayQueuedCard())
    assert scried.pending_scry_cards == (BLOCK.key,)
    assert scried.autoplay_queue == (FIRST.key,)
    assert all(isinstance(action, ChooseScryDiscards) for action in legal_actions(scried))
    resolved = step(scried, ChooseScryDiscards())
    assert PlayQueuedCard() in legal_actions(resolved)
    final = step(resolved, PlayQueuedCard())
    assert (final.enemy_hp, final.energy, final.cards_played_this_turn) == (18, 3, 2)


def test_queued_x_cost_card_uses_zero_energy_even_with_normal_minimum():
    one = PotionDefinition("draw_x_play", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(one,), enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [X_CARD.key]
    chosen = step(step(state, UsePotion(0)), ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert (played.enemy_hp, played.energy) == (19, 3)


def test_nested_queued_play_exhausts_its_drawn_card():
    one = PotionDefinition("draw_nested", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(one,), enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [FIRST.key, EXHAUST_DRAW.key]
    outer = step(step(state, UsePotion(0)), ChooseAutoplayOrder((0,)))
    inner = step(outer, PlayQueuedCard())
    assert inner.discard_pile == [EXHAUST_DRAW.key]
    assert inner.pending_autoplay_exhaust
    chosen = step(inner, ChooseAutoplayOrder((0,)))
    final = step(chosen, PlayQueuedCard())
    assert final.exhaust_pile == [FIRST.key]
    assert final.discard_pile == [EXHAUST_DRAW.key]
    assert (final.enemy_hp, final.energy) == (18, 3)


def test_queued_power_stays_active_when_other_drawn_cards_exhaust():
    one = PotionDefinition("draw_exhaust", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF,
               exhaust_queued_played=True),))
    state = new_game(deck=(), cards=CARDS, potions=(one,), enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [POWER.key]
    chosen = step(step(state, UsePotion(0)), ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert played.block == 2
    assert played.exhaust_pile == []
    assert played.active_powers == [POWER.key]


def test_exhausting_queued_play_waits_for_scry_choice_before_placement():
    one = PotionDefinition("draw_exhaust_scry", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF,
               exhaust_queued_played=True),))
    state = new_game(deck=(), cards=CARDS, potions=(one,), enemy_attack=0)
    state.hand = []
    state.draw_pile = [BLOCK.key, SCRY.key]
    chosen = step(step(state, UsePotion(0)), ChooseAutoplayOrder((0,)))
    pending = step(chosen, PlayQueuedCard())
    assert pending.pending_scry_cards == (BLOCK.key,)
    assert pending.exhaust_pile == []
    resolved = step(pending, ChooseScryDiscards())
    assert resolved.exhaust_pile == [SCRY.key]
    assert resolved.discard_pile == []


def test_ordered_autoplay_encoder_exposes_draw_count_and_free_play():
    tokens = mechanic_tokens(POTION)
    assert any(token.effect_type == EffectType.DRAW_AND_QUEUE_PLAY
               and token.amount == pytest.approx(math.log1p(3)) for token in tokens)
    assert any(token.kind == 98 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
    assert any(token.kind == 99 and token.resource == Resource.HAND_CARDS
               for token in tokens)
    assert any(token.kind == 100 and token.resource == Resource.ENERGY
               for token in tokens)


def test_exhausting_autoplay_encoder_adds_exhaust_destination():
    tokens = mechanic_tokens(EXHAUST_DRAW)
    assert any(token.kind == 101 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
    assert not any(token.kind == 101 for token in mechanic_tokens(POTION))
