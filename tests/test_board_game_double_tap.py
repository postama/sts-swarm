from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DOUBLE_TAP
from spire_rl.game.content.board_game.powers import DOUBLE_ATTACK


def test_double_tap_grants_one_replay_for_next_attack():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [DOUBLE_TAP.key, "BGStrike_R"]
    tapped = step(state, PlayCard(0))
    assert tapped.attack_replays == 1
    assert tapped.power_stacks[DOUBLE_ATTACK.key] == 1
    attacked = step(tapped, PlayCard(0))
    assert (attacked.enemy_hp, attacked.attack_replays) == (8, 0)
    assert attacked.energy == state.energy - 2


def test_upgraded_double_tap_costs_zero():
    assert CARDS[DOUBLE_TAP.key] is DOUBLE_TAP
    assert CARDS[DOUBLE_TAP.upgrade.key] is DOUBLE_TAP.upgrade
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DOUBLE_TAP.upgrade.key]
    result = step(state, PlayCard(0))
    assert result.energy == state.energy
    assert result.attack_replays == 1


def test_double_tap_encoder_contains_power_and_upgrade_cost():
    base = mechanic_tokens(DOUBLE_TAP)
    upgraded = mechanic_tokens(DOUBLE_TAP.upgrade)
    assert any(t.effect_type == EffectType.APPLY_POWER for t in base)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_REPLAY for t in base)
    assert base[2].amount > upgraded[2].amount
