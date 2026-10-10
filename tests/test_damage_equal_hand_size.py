import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


ATTACK = CardDefinition("hand-size-damage-test", 0, (
    Effect(EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE, 0, Target.ENEMY),
))
SKILL = CardDefinition("hand-size-filler", 0, ())
CARDS = {card.key: card for card in (ATTACK, SKILL)}


def test_hand_size_damage_excludes_played_card_and_uses_strength():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SKILL.key, ATTACK.key, SKILL.key]
    state.player_strength = 1
    played = step(state, PlayCard(1))
    assert played.enemy_hp == state.enemy_hp - 3
    assert state.hand == [SKILL.key, ATTACK.key, SKILL.key]


def test_hand_size_damage_can_be_zero_without_other_cards():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [ATTACK.key]
    played = step(state, PlayCard(0))
    assert played.enemy_hp == state.enemy_hp


def test_hand_size_damage_encoding_links_count_and_damage_amount():
    tokens = mechanic_tokens(ATTACK)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE and
               token.resource == Resource.HAND_CARDS and
               token.amount == math.log1p(0) for token in tokens)
    assert SemanticEntityEncoder()(ATTACK).shape == (64,)


def test_hand_size_damage_requires_enemy_target():
    with pytest.raises(ValueError, match="hand-size damage"):
        Effect(EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE, 0, Target.SELF)
