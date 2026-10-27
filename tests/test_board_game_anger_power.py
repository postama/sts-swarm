"""Pinned source: powers/BGAngerPower.java."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Resource, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.enemies.gremlin_nob import make_gremlin_nob
from spire_rl.game.content.board_game.powers import ANGER, POWERS
from spire_rl.game.definitions import DamageKind


SKILL = CardDefinition("anger_test_skill", 0, (), card_kind=CardKind.SKILL)
ATTACK = CardDefinition("anger_test_attack", 0, (), card_kind=CardKind.ATTACK)


def test_anger_power_damages_player_for_skill_use():
    skill = CardDefinition("block_skill", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), card_kind=CardKind.SKILL)
    enemy = EnemyDefinition("angry", hp=10, attack=0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ANGER),
    ))
    state = new_game(deck=(skill.key,), cards={skill.key: skill},
                     hand_size=1, enemy=enemy)
    state = step(state, PlayCard(0))
    assert (state.player_hp, state.block) == (30, 1)


def test_anger_hits_for_each_skill_and_respects_block():
    state = new_game(deck=(), cards={SKILL.key: SKILL}, enemy=make_gremlin_nob())
    state = step(state, EndTurn())
    state.enemy_power_stacks[ANGER.key] = 2
    state.block = 1
    state.hand = [SKILL.key, SKILL.key]
    first = step(state, PlayCard(0))
    assert (first.player_hp, first.block) == (29, 0)
    second = step(first, PlayCard(0))
    assert (second.player_hp, second.block) == (27, 0)


def test_anger_does_not_trigger_for_attack_card():
    state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy=make_gremlin_nob())
    state = step(state, EndTurn())
    state.hand = [ATTACK.key]
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.enemy_power_stacks[ANGER.key]) == (30, 1)


def test_anger_model_inputs_link_skill_trigger_to_player_hp():
    assert POWERS[ANGER.key] is ANGER
    tokens = mechanic_tokens(ANGER)
    assert any(token.trigger == Trigger.SKILL_CARD_PLAYED for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.resource == Resource.PLAYER_HP
               and token.damage_kind == DamageKind.THORNS
               and token.amount == math.log1p(1)
               for token in tokens)
