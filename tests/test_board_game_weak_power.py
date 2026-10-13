from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, WEAK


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
    assert any(token.kind == 127 for token in tokens)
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
