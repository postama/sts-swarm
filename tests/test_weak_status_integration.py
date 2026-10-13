from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import BLIND
from spire_rl.game.content.board_game.powers import WEAK


def test_source_blind_registers_weak_power_and_attack_spends_it():
    state = new_game(deck=(BLIND.key,), cards={BLIND.key: BLIND},
                     hand_size=1, enemy_attack=2)
    applied = step(state, PlayCard(0))
    assert applied.enemy_weak == applied.enemy_power_stacks[WEAK.key] == 1
    result = step(applied, EndTurn())
    assert result.player_hp == 29
    assert result.enemy_weak == 0
    assert WEAK.key not in result.enemy_power_stacks


def test_direct_player_weak_tracks_source_power_until_attack():
    weaken = CardDefinition("direct_player_weak_fixture", 0, (
        Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
    ))
    attack = CardDefinition("direct_weak_attack_fixture", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={weaken.key: weaken, attack.key: attack},
                     enemy_hp=10)
    state.hand = [weaken.key, attack.key]
    applied = step(state, PlayCard(0))
    assert applied.player_weak == applied.power_stacks[WEAK.key] == 1
    result = step(applied, PlayCard(0))
    assert result.enemy_hp == 9
    assert WEAK.key not in result.power_stacks
