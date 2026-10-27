from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, VULNERABLE


def test_source_vulnerable_power_caps_and_is_spent_by_normal_attack():
    assert POWERS[VULNERABLE.key] is VULNERABLE
    grant = CardDefinition("grant_source_vulnerable", 0, (
        Effect(EffectType.APPLY_POWER, 4, Target.ENEMY, power=VULNERABLE),
    ))
    attack = CardDefinition("source_vulnerable_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant, attack.key: attack},
                     enemy_hp=10)
    state.hand = [grant.key, attack.key]
    active = step(state, PlayCard(0))
    assert active.enemy_vulnerable == active.enemy_power_stacks[VULNERABLE.key] == 3
    result = step(active, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable,
            result.enemy_power_stacks[VULNERABLE.key]) == (6, 2, 2)
    tokens = mechanic_tokens(VULNERABLE)
    assert any(token.kind == 128
               and token.resource == Resource.INCOMING_NORMAL_DAMAGE
               for token in tokens)
    assert SemanticEntityEncoder()(VULNERABLE).shape == (64,)


def test_source_vulnerable_power_on_player_doubles_next_enemy_attack():
    grant = CardDefinition("grant_source_player_vulnerable", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=VULNERABLE),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_attack=2)
    state.hand = [grant.key]
    active = step(state, PlayCard(0))
    result = step(active, EndTurn())
    assert (result.player_hp, result.player_vulnerable) == (26, 0)
    assert VULNERABLE.key not in result.power_stacks


def test_blocked_normal_attack_still_spends_enemy_vulnerable():
    attack = CardDefinition("vulnerable_blocked_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={attack.key: attack}, enemy_hp=10)
    state.enemy_block = 4
    state.enemy_vulnerable = 1
    state.hand = [attack.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block,
            result.enemy_vulnerable) == (10, 0, 0)


def test_player_weak_and_enemy_vulnerable_cancel_on_normal_attack():
    attack = CardDefinition("vulnerable_weak_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={attack.key: attack}, enemy_hp=10)
    state.player_weak = 1
    state.enemy_vulnerable = 1
    state.hand = [attack.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_weak,
            result.enemy_vulnerable) == (8, 0, 0)
