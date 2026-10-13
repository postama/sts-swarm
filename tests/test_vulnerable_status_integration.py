from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import BASH, CARDS, STRIKE_RED
from spire_rl.game.content.board_game.powers import VULNERABLE


def test_source_bash_registers_vulnerable_power_and_attack_spends_it():
    state = new_game(deck=(BASH.key, STRIKE_RED.key), cards=CARDS,
                     hand_size=2, enemy_hp=20)
    state.hand = [BASH.key, STRIKE_RED.key]
    state.draw_pile = []
    applied = step(state, PlayCard(0))
    assert applied.enemy_vulnerable == applied.enemy_power_stacks[VULNERABLE.key] == 1
    result = step(applied, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (16, 0)
    assert VULNERABLE.key not in result.enemy_power_stacks


def test_bash_reapplication_at_cap_keeps_source_power_in_sync():
    state = new_game(deck=(BASH.key,), cards=CARDS, hand_size=1,
                     enemy_hp=20)
    state.enemy_vulnerable = 3
    result = step(state, PlayCard(0))
    assert result.enemy_vulnerable == result.enemy_power_stacks[VULNERABLE.key] == 3


def test_direct_player_vulnerable_tracks_source_power_until_attack():
    apply = CardDefinition("direct_player_vulnerable_fixture", 0, (
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
    ))
    state = new_game(deck=(), cards={apply.key: apply}, enemy_attack=2)
    state.hand = [apply.key]
    active = step(state, PlayCard(0))
    assert active.player_vulnerable == active.power_stacks[VULNERABLE.key] == 1
    result = step(active, EndTurn())
    assert (result.player_hp, result.player_vulnerable) == (26, 0)
    assert VULNERABLE.key not in result.power_stacks
