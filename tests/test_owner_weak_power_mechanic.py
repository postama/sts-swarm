import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Resource, Target,
                           new_game, step)


WEAK = PowerDefinition("owner_weak_fixture", (), max_stacks=3,
                       status_effect=EffectType.APPLY_WEAK)


def test_owner_weak_power_tracks_player_attack_use():
    grant = CardDefinition("grant_player_weak", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=WEAK),
    ))
    attack = CardDefinition("weak_attack_fixture", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant, attack.key: attack},
                     enemy_hp=10)
    state.hand = [grant.key, attack.key, attack.key]
    active = step(state, PlayCard(0))
    assert active.player_weak == active.power_stacks[WEAK.key] == 2
    first = step(active, PlayCard(0))
    assert (first.enemy_hp, first.player_weak, first.power_stacks[WEAK.key]) == (9, 1, 1)
    second = step(first, PlayCard(0))
    assert (second.enemy_hp, second.player_weak) == (8, 0)
    assert WEAK.key not in second.power_stacks
    tokens = mechanic_tokens(WEAK)
    assert any(token.kind == 127 and token.resource == Resource.OUTGOING_NORMAL_DAMAGE
               for token in tokens)
    assert SemanticEntityEncoder()(WEAK).shape == (64,)


def test_owner_weak_power_tracks_enemy_attack_use():
    grant = CardDefinition("grant_enemy_weak", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=WEAK),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_attack=2)
    state.hand = [grant.key]
    active = step(state, PlayCard(0))
    assert active.enemy_weak == active.enemy_power_stacks[WEAK.key] == 2
    first = step(active, EndTurn())
    assert (first.player_hp, first.enemy_weak,
            first.enemy_power_stacks[WEAK.key]) == (29, 1, 1)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_weak) == (28, 0)
    assert WEAK.key not in second.enemy_power_stacks


def test_owner_weak_rejects_unimplemented_status_effects():
    with pytest.raises(ValueError):
        PowerDefinition("bad_owner_status", (), status_effect=EffectType.APPLY_POISON)
