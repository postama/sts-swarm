"""A card may copy the latest eligible Attack or Skill at chosen X cost."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, PlayCard, Resource, Target, legal_actions,
                           new_game, step)


ATTACK = CardDefinition("test-attack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("test-skill", 0, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
), card_kind=CardKind.SKILL)
COPY = CardDefinition("test-copy", -1, (
    Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 1, Target.SELF),
), card_kind=CardKind.SKILL, exhaust=True)
UNCOPYABLE = CardDefinition("test-uncopyable", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), card_kind=CardKind.SKILL, copyable=False)
CHOOSE = CardDefinition("test-choose", 0, (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
           min_chosen_cards=1),
), card_kind=CardKind.SKILL)


def _state(*cards: CardDefinition):
    catalog = {card.key: card for card in (ATTACK, SKILL, COPY,
                                           UNCOPYABLE, CHOOSE)}
    state = new_game(seed=1, deck=(), cards=catalog, enemy_hp=20,
                     enemy_attack=0)
    state.hand = [card.key for card in cards]
    state.draw_pile = []
    return state


def test_x_choice_copies_latest_matching_cost_and_spends_energy_once():
    state = _state(ATTACK, SKILL, COPY)
    assert not any(isinstance(action, PlayCard) and action.hand_index == 2
                   for action in legal_actions(state))
    after_attack = step(state, PlayCard(0))
    after_skill = step(after_attack, PlayCard(0))
    assert PlayCard(0, x_energy=0) in legal_actions(after_skill)
    assert PlayCard(0, x_energy=1) in legal_actions(after_skill)
    assert PlayCard(0, x_energy=2) not in legal_actions(after_skill)
    copied_skill = step(after_skill, PlayCard(0, x_energy=0))
    assert copied_skill.block == 6
    assert copied_skill.enemy_hp == 18
    assert copied_skill.energy == 2
    assert copied_skill.exhaust_pile == [COPY.key]

    copied_attack = step(after_skill, PlayCard(0, x_energy=1))
    assert copied_attack.enemy_hp == 16
    assert copied_attack.block == 3
    assert copied_attack.energy == 1
    assert not any("#doppelganger-copy" in key for key in copied_attack.cards)


def test_uncopyable_cards_do_not_unlock_choice_and_history_resets_next_turn():
    state = _state(UNCOPYABLE, COPY)
    after = step(state, PlayCard(0))
    assert not any(isinstance(action, PlayCard) for action in legal_actions(after))

    state = _state(ATTACK, COPY)
    after = step(state, PlayCard(0))
    ended = step(after, EndTurn())
    assert ended.played_cards_this_turn == ()
    assert PlayCard(0, x_energy=1) not in legal_actions(ended)


def test_copy_uses_the_selected_cards_of_a_chosen_effect():
    state = _state(CHOOSE, ATTACK, ATTACK, COPY)
    played = step(state, PlayCard(0, hand_indices=(0,)))
    assert played.hand == [ATTACK.key, COPY.key]
    copied_action = PlayCard(1, x_energy=0, hand_indices=(0,))
    assert copied_action in legal_actions(played)
    copied = step(played, copied_action)
    assert copied.hand == []
    assert copied.exhaust_pile == [ATTACK.key, ATTACK.key, COPY.key]


def test_copy_effect_encoder_relates_history_and_energy():
    resources = {token.resource for token in mechanic_tokens(COPY)
                 if token.effect_type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST}
    assert resources == {Resource.CARDS_PLAYED_THIS_TURN, Resource.ENERGY}
    with pytest.raises(ValueError, match="played-card copy"):
        Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 0, Target.SELF)
