from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, WEAK
from spire_rl.game.content.board_game.enemies.lagavulin import make_lagavulin


def test_source_weak_power_caps_at_three_and_is_spent_after_enemy_attacks():
    assert POWERS[WEAK.key] is WEAK
    grant = CardDefinition("grant_source_weak", 0, (
        Effect(EffectType.APPLY_POWER, 4, Target.ENEMY, power=WEAK),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_attack=2)
    state.hand = [grant.key]
    active = step(state, PlayCard(0))
    assert active.enemy_weak == active.enemy_power_stacks[WEAK.key] == 3
    after_attack = step(active, EndTurn())
    assert (after_attack.player_hp, after_attack.enemy_weak,
            after_attack.enemy_power_stacks[WEAK.key]) == (29, 2, 2)
    tokens = mechanic_tokens(WEAK)
    assert any(token.kind == 126 for token in tokens)
    assert any(token.kind == 127
               and token.resource == Resource.OUTGOING_NORMAL_DAMAGE
               for token in tokens)
    assert SemanticEntityEncoder()(WEAK).shape == (64,)


def test_source_weak_power_can_be_applied_to_player():
    grant = CardDefinition("grant_source_player_weak", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=WEAK),
    ))
    attack = CardDefinition("source_weak_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant, attack.key: attack},
                     enemy_hp=10)
    state.hand = [grant.key, attack.key]
    active = step(state, PlayCard(0))
    result = step(active, PlayCard(0))
    assert result.enemy_hp == 9
    assert result.player_weak == 0
    assert WEAK.key not in result.power_stacks


def test_enemy_weak_is_not_spent_on_debuff_turn():
    grant = CardDefinition("weak_lagavulin", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=WEAK),
    ))
    state = new_game(deck=(), cards={grant.key: grant},
                     enemy=make_lagavulin(1))
    state.hand = [grant.key]
    weakened = step(state, PlayCard(0))
    siphon = step(weakened, EndTurn())
    assert (siphon.player_weak, siphon.enemy_weak) == (2, 2)
    attack = step(siphon, EndTurn())
    assert (attack.player_hp, attack.enemy_weak) == (27, 1)


def test_enemy_weak_and_player_vulnerable_cancel_for_same_normal_hit():
    state = new_game(deck=(), enemy_attack=3)
    state.enemy_weak = 1
    state.player_vulnerable = 1
    result = step(state, EndTurn())
    assert (result.player_hp, result.enemy_weak,
            result.player_vulnerable) == (27, 0, 0)
