import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)


def test_poison_proccer_damages_hp_once_and_preserves_tokens():
    proccer = PowerDefinition("poison_proccer_fixture", (), (
        TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
            Effect(EffectType.PROC_POISON, 0, Target.ENEMY),
        )),
    ), max_stacks=1)
    grant = CardDefinition("grant_poison_proccer_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=proccer),
    ))
    poison = CardDefinition("poison_proccer_attack_fixture", 0, (
        Effect(EffectType.APPLY_POISON, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant, poison.key: poison},
                     enemy_hp=10, enemy_attack=0)
    state.hand = [grant.key, poison.key]
    state.enemy_block = 5
    result = step(step(step(state, PlayCard(0)), PlayCard(0)), EndTurn())
    assert (result.enemy_hp, result.enemy_poison) == (8, 2)
    assert any(token.kind == 125 for token in mechanic_tokens(proccer))
    assert SemanticEntityEncoder()(proccer).shape == (64,)


def test_poison_proc_requires_zero_amount_and_enemy_target():
    with pytest.raises(ValueError):
        Effect(EffectType.PROC_POISON, 1, Target.ENEMY)
    with pytest.raises(ValueError):
        Effect(EffectType.PROC_POISON, 0, Target.PLAYER)
