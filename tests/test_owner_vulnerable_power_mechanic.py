from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Resource, Target,
                           new_game, step)


VULNERABLE = PowerDefinition("owner_vulnerable_fixture", (), max_stacks=3,
                             status_effect=EffectType.APPLY_VULNERABLE)


def test_owner_vulnerable_power_tracks_enemy_hp_damage_and_attack_use():
    grant = CardDefinition("grant_enemy_vulnerable", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=VULNERABLE),
    ))
    attack = CardDefinition("vulnerable_attack_fixture", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant, attack.key: attack},
                     enemy_hp=10)
    state.hand = [grant.key, attack.key, attack.key]
    active = step(state, PlayCard(0))
    assert active.enemy_vulnerable == active.enemy_power_stacks[VULNERABLE.key] == 2
    first = step(active, PlayCard(0))
    assert (first.enemy_hp, first.enemy_vulnerable,
            first.enemy_power_stacks[VULNERABLE.key]) == (6, 1, 1)
    second = step(first, PlayCard(0))
    assert (second.enemy_hp, second.enemy_vulnerable) == (2, 0)
    assert VULNERABLE.key not in second.enemy_power_stacks
    tokens = mechanic_tokens(VULNERABLE)
    assert any(token.kind == 128 and token.resource == Resource.INCOMING_NORMAL_DAMAGE
               for token in tokens)
    assert SemanticEntityEncoder()(VULNERABLE).shape == (64,)


def test_owner_vulnerable_power_tracks_player_damage_and_attack_use():
    grant = CardDefinition("grant_player_vulnerable", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=VULNERABLE),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_attack=2)
    state.hand = [grant.key]
    active = step(state, PlayCard(0))
    assert active.player_vulnerable == active.power_stacks[VULNERABLE.key] == 1
    result = step(active, EndTurn())
    assert (result.player_hp, result.player_vulnerable) == (26, 0)
    assert VULNERABLE.key not in result.power_stacks
