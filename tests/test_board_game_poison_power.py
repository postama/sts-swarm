import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EndTurn, EnemyDefinition, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.powers import POISON, POISON_PROCCER, POWERS


def test_source_poison_power_tracks_tokens_and_procs_without_decay():
    assert POWERS[POISON.key] is POISON
    grant = CardDefinition("grant_source_poison_power", 0, (
        Effect(EffectType.APPLY_POWER, 3, Target.ENEMY, power=POISON),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [grant.key]
    applied = step(state, PlayCard(0))
    assert applied.enemy_poison == applied.enemy_power_stacks[POISON.key] == 3
    assert applied.power_stacks[POISON_PROCCER.key] == 1
    applied.enemy_block = 5
    result = step(applied, EndTurn())
    assert (result.enemy_hp, result.enemy_poison) == (7, 3)
    assert any(token.kind == 117 for token in mechanic_tokens(POISON))
    assert SemanticEntityEncoder()(POISON).shape == (64,)


def test_source_poison_power_caps_at_thirty_tokens():
    grant = CardDefinition("grant_capped_source_poison", 0, (
        Effect(EffectType.APPLY_POWER, 31, Target.ENEMY, power=POISON),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_hp=100)
    state.hand = [grant.key]
    result = step(state, PlayCard(0))
    assert result.enemy_poison == result.enemy_power_stacks[POISON.key] == 30


def test_poison_pool_is_shared_across_enemies_for_apply_and_multiply():
    first = CardDefinition("poison_pool_first", 0, (
        Effect(EffectType.APPLY_POISON, 29, Target.ENEMY),
    ))
    second = CardDefinition("poison_pool_second", 0, (
        Effect(EffectType.APPLY_POISON, 3, Target.CHOSEN_ENEMY),
    ))
    multiply = CardDefinition("poison_pool_multiply", 0, (
        Effect(EffectType.MULTIPLY_POISON, 2, Target.ENEMY),
    ))
    cards = {card.key: card for card in (first, second, multiply)}
    state = new_game(deck=(), cards=cards, enemies=(
        EnemyDefinition("first", 100, 0), EnemyDefinition("second", 100, 0)))
    state.hand = [first.key, second.key, multiply.key]
    poisoned = step(state, PlayCard(0))
    chosen = step(step(poisoned, PlayCard(0)), ChooseEnemyTarget(1))
    assert (chosen.enemy_poison, chosen.enemy_members[1].poison) == (29, 1)
    assert (chosen.enemy_power_stacks[POISON.key],
            chosen.enemy_members[1].power_stacks[POISON.key]) == (29, 1)
    multiplied = step(chosen, PlayCard(0))
    assert (multiplied.enemy_poison, multiplied.enemy_members[1].poison) == (29, 1)


def test_poison_power_encodes_shared_token_pool_and_enemy_poison():
    tokens = mechanic_tokens(POISON)
    assert any(token.kind == 29
               and token.resource == Resource.TOTAL_ENEMY_POISON
               and token.amount == math.log1p(30) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.resource == Resource.ENEMY_POISON
               and token.amount == math.log1p(1) for token in tokens)
