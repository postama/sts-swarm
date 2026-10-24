"""Normal damage to an enemy triggers independently of card kind and HP loss."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.engine import _resolve


RESPONSE = PowerDefinition("respond-to-normal", (), (
    TriggeredEffect(Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))
ATTACK_RESPONSE = PowerDefinition("respond-to-normal-attack", (), (
    TriggeredEffect(Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), requires_attack=True),
))
SKILL = CardDefinition("damaging-skill", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("normal-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def test_normal_damage_trigger_fires_for_skill_and_blocked_attack():
    state = new_game(deck=(), cards={card.key: card for card in (SKILL, ATTACK)},
                     enemy_hp=10, enemy_attack=0)
    state.hand = [SKILL.key, ATTACK.key]
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=RESPONSE))
    after_skill = step(state, PlayCard(0))
    assert (after_skill.enemy_hp, after_skill.enemy_block, after_skill.block) == (10, 1, 1)
    after_attack = step(after_skill, PlayCard(0))
    assert (after_attack.enemy_hp, after_attack.enemy_block, after_attack.block) == (10, 0, 2)


def test_thorns_damage_does_not_trigger_normal_damage_response():
    state = new_game(deck=(), enemy_hp=10, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=RESPONSE))
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
                           damage_kind=DamageKind.THORNS))
    assert state.block == 0
    assert state.enemy_hp == 9


def test_trigger_is_part_of_power_semantics():
    tokens = mechanic_tokens(RESPONSE)
    assert any(token.trigger == Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED
               for token in tokens)


def test_normal_damage_can_require_an_attack_card():
    state = new_game(deck=(), cards={card.key: card for card in (SKILL, ATTACK)},
                     enemy_hp=10, enemy_attack=0)
    state.hand = [SKILL.key, ATTACK.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=ATTACK_RESPONSE))
    after_skill = step(state, PlayCard(0))
    assert (after_skill.enemy_hp, after_skill.block) == (9, 0)
    after_attack = step(after_skill, PlayCard(0))
    assert (after_attack.enemy_hp, after_attack.block) == (8, 1)
    assert any(token.kind == 299 for token in mechanic_tokens(ATTACK_RESPONSE))


def test_attack_condition_requires_normal_damage_trigger():
    with pytest.raises(ValueError, match="attack condition"):
        TriggeredEffect(Trigger.TURN_START, 1.0, (), requires_attack=True)
