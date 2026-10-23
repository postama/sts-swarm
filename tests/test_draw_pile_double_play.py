"""Chosen draw-pile cards play twice without duplicating the original card."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseDrawPileCardToPlayTwice,
                           Effect, EffectType, IllegalAction, PlayCard,
                           PlayQueuedCard, Resource, Target, legal_actions,
                           new_game, step)


DOUBLE_PLAY = CardDefinition("double-play", 0, (
    Effect(EffectType.SEARCH_DRAW_TO_PLAY_TWICE, 1, Target.SELF),
    Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF),
), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("test-attack", 2, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("test-skill", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), card_kind=CardKind.SKILL, exhaust=True)
POWER = CardDefinition("test-power", 1, (), card_kind=CardKind.POWER, power=True)
NONREPLAYABLE = CardDefinition("test-nonreplayable", 1, SKILL.effects,
                               card_kind=CardKind.SKILL, replayable=False)
CARDS = {card.key: card for card in (DOUBLE_PLAY, ATTACK, SKILL, POWER,
                                     NONREPLAYABLE)}


@pytest.mark.parametrize("chosen,expected_hp,expected_block", (
    (ATTACK, 14, 0), (SKILL, 20, 4),
))
def test_double_play_chooses_attack_or_skill_for_free_and_exhausts_original(
        chosen, expected_hp, expected_block):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [DOUBLE_PLAY.key]
    state.draw_pile = [POWER.key, chosen.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseDrawPileCardToPlayTwice(1),)
    with pytest.raises(IllegalAction):
        step(pending, ChooseDrawPileCardToPlayTwice(0))
    selected = step(pending, ChooseDrawPileCardToPlayTwice(1))
    assert selected.draw_pile == [POWER.key]
    assert len(selected.purged_queued_cards) == 1
    first = step(selected, PlayQueuedCard())
    assert not first.purged_queued_cards
    assert first.exhaust_pile == []
    assert first.energy == 3
    last = step(first, PlayQueuedCard())
    assert (last.enemy_hp, last.block) == (expected_hp, expected_block)
    assert last.exhaust_pile == [chosen.key]
    assert last.discard_pile == [DOUBLE_PLAY.key]
    assert last.cards_played_this_turn == 3
    assert set(last.cards) == set(CARDS)


def test_double_play_with_no_eligible_card_still_shuffles():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DOUBLE_PLAY.key]
    state.draw_pile = [POWER.key, NONREPLAYABLE.key]
    after = step(state, PlayCard(0))
    assert not after.pending_draw_double_play
    assert not after.pending_draw_shuffle
    assert after.autoplay_queue == ()


def test_double_play_choice_excludes_nonreplayable_cards():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DOUBLE_PLAY.key]
    state.draw_pile = [NONREPLAYABLE.key, ATTACK.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseDrawPileCardToPlayTwice(1),)


def test_double_play_has_choice_and_repeat_semantics_in_encoder():
    tokens = mechanic_tokens(DOUBLE_PLAY)
    assert any(token.effect_type == EffectType.SEARCH_DRAW_TO_PLAY_TWICE and
               token.resource == Resource.DRAW_PILE_CARDS for token in tokens)
    assert {token.card_kind for token in tokens if token.kind == 139} == {
        CardKind.ATTACK, CardKind.SKILL}
    assert any(token.kind == 140 and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.kind == 141 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(DOUBLE_PLAY).shape == (16,)


def test_double_play_effect_requires_one_self_targeted_card():
    with pytest.raises(ValueError):
        Effect(EffectType.SEARCH_DRAW_TO_PLAY_TWICE, 2, Target.SELF)
    with pytest.raises(ValueError):
        Effect(EffectType.SEARCH_DRAW_TO_PLAY_TWICE, 1, Target.ENEMY)
