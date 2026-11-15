"""Nemesis's source Intangible blocks damage for the next player turn."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.powers import INTANGIBLE_ENEMY, POWERS
from spire_rl.game.engine import _resolve


ATTACK = CardDefinition("intangible-test-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def test_intangible_negates_damage_and_expires_after_next_enemy_turn():
    assert POWERS[INTANGIBLE_ENEMY.key] is INTANGIBLE_ENEMY
    state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [ATTACK.key, ATTACK.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=INTANGIBLE_ENEMY))
    protected = step(state, PlayCard(0))
    assert protected.enemy_hp == 10
    after_first_enemy_turn = step(protected, EndTurn())
    assert INTANGIBLE_ENEMY.key in after_first_enemy_turn.enemy_power_stacks
    _resolve(after_first_enemy_turn, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                           power=INTANGIBLE_ENEMY))
    assert after_first_enemy_turn.enemy_power_turn_ends_remaining[INTANGIBLE_ENEMY.key] == 1
    after_second_enemy_turn = step(after_first_enemy_turn, EndTurn())
    assert INTANGIBLE_ENEMY.key not in after_second_enemy_turn.enemy_power_stacks
    hit = step(after_second_enemy_turn, PlayCard(0))
    assert hit.enemy_hp == 6


def test_intangible_source_behavior_is_encoded():
    tokens = mechanic_tokens(INTANGIBLE_ENEMY)
    assert any(token.kind == 142 and token.resource == Resource.ENEMY_HP
               for token in tokens)
    assert any(token.kind == 315 and token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.ENEMY_HP for token in tokens)
    assert any(token.kind == 143 and token.resource == Resource.TURN_NUMBER
               for token in tokens)


def test_printed_intangible_prevents_poison_hp_loss_but_keeps_poison_tokens():
    state = new_game(deck=(), enemy_hp=10, enemy_attack=0)
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=INTANGIBLE_ENEMY))
    _resolve(state, Effect(EffectType.APPLY_POISON, 3, Target.ENEMY))
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_block, state.enemy_poison) == (10, 2, 3)
    _resolve(state, Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                           power=INTANGIBLE_ENEMY))
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_block, state.enemy_poison) == (7, 2, 3)
