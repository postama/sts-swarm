from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, new_game, step)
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
