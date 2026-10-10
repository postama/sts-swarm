import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Resource, Target, Trigger,
                           new_game, step)
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("next-attack-test", (
    Effect(EffectType.GAIN_NEXT_ATTACK_STRENGTH, 1, Target.SELF),
))
SKILL = CardDefinition("next-attack-skill", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
ATTACK = CardDefinition("next-attack-hit", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
LIMIT = CardDefinition("next-attack-limit", 0, (Effect(EffectType.DOUBLE_STRENGTH, 0, Target.SELF),))
CARDS = {card.key: card for card in (SKILL, ATTACK, LIMIT)}


def test_next_attack_strength_survives_skill_and_expires_after_attack():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SKILL.key, ATTACK.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    assert (state.player_strength, state.next_attack_strength) == (1, 1)
    skilled = step(state, PlayCard(0))
    assert (skilled.player_strength, skilled.power_stacks[POWER.key]) == (1, 1)
    attacked = step(skilled, PlayCard(0))
    assert attacked.enemy_hp == skilled.enemy_hp - 3
    assert (attacked.player_strength, attacked.next_attack_strength) == (0, 0)
    assert POWER.key not in attacked.power_stacks


def test_limit_break_doubles_permanent_strength_but_not_next_attack_bonus():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [LIMIT.key, ATTACK.key]
    state.player_strength = 3
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    limited = step(state, PlayCard(0))
    assert (limited.player_strength, limited.next_attack_strength) == (7, 1)
    attacked = step(limited, PlayCard(0))
    assert attacked.enemy_hp == limited.enemy_hp - 9
    assert attacked.player_strength == 6


def test_next_attack_bonus_at_strength_cap_does_not_lower_strength():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [ATTACK.key]
    state.player_strength = 8
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    assert state.next_attack_strength == 0
    attacked = step(state, PlayCard(0))
    assert attacked.player_strength == 8
    assert POWER.key not in attacked.power_stacks


def test_next_attack_strength_encoding_marks_strength_and_expiry():
    tokens = mechanic_tokens(POWER)
    assert any(token.effect_type == EffectType.GAIN_NEXT_ATTACK_STRENGTH and
               token.resource == Resource.PLAYER_STRENGTH and
               token.trigger == Trigger.ATTACK_CARD_PLAYED and
               token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(POWER).shape == (64,)


def test_next_attack_strength_requires_positive_self_target():
    with pytest.raises(ValueError, match="next-Attack Strength"):
        Effect(EffectType.GAIN_NEXT_ATTACK_STRENGTH, 0, Target.SELF)
