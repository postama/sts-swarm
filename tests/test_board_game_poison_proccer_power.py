from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           EnemyDefinition, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POISON, POISON_PROCCER, POWERS


def test_poison_proccer_source_power_resolves_at_player_end_turn():
    assert POWERS[POISON_PROCCER.key] is POISON_PROCCER
    grant = CardDefinition("grant_source_poison_proccer", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=POISON_PROCCER),
        Effect(EffectType.APPLY_POISON, 3, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [grant.key]
    poisoned = step(state, PlayCard(0))
    poisoned.enemy_block = 5
    result = step(poisoned, EndTurn())
    assert (result.enemy_hp, result.enemy_poison) == (7, 3)
    tokens = mechanic_tokens(POISON_PROCCER)
    assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
    assert any(token.kind == 125 for token in tokens)


def test_poison_proccer_treats_every_poisoned_enemy_once_without_spending_tokens():
    grant = CardDefinition("poison_every_enemy", 0, (
        Effect(EffectType.APPLY_POISON, 2, Target.ALL_ENEMIES),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemies=(
        EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
    state.hand = [grant.key]
    poisoned = step(state, PlayCard(0))
    assert poisoned.power_stacks[POISON_PROCCER.key] == 1
    assert poisoned.enemy_power_stacks[POISON.key] == 2
    assert poisoned.enemy_members[1].power_stacks[POISON.key] == 2

    result = step(poisoned, EndTurn())
    assert (result.enemy_hp, result.enemy_members[1].hp) == (8, 8)
    assert (result.enemy_poison, result.enemy_members[1].poison) == (2, 2)
    tokens = mechanic_tokens(POISON_PROCCER)
    assert any(token.kind == 4
               and token.trigger == Trigger.END_TURN_BEFORE_CARDS
               for token in tokens)
    assert any(token.kind == 5
               and token.effect_type == EffectType.PROC_POISON
               and token.target == Target.ALL_ENEMIES
               for token in tokens)
