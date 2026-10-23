from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           PlayCard, ReplayCard, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import BURST, CARDS, DOUBLE_TAP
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


def test_double_tap_cannot_be_played_twice_but_does_not_consume_burst():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BURST.key, DOUBLE_TAP.key, "BGDefend_G"]
    after_burst = step(state, PlayCard(0))
    after_tap = step(after_burst, PlayCard(0))
    assert after_tap.pending_skill_replay is None
    assert after_tap.skill_replays == 1
    assert after_tap.attack_replays == 1
    assert after_tap.power_stacks[DOUBLE_ATTACK.key] == 1
    after_defend = step(after_tap, PlayCard(0))
    assert after_defend.pending_skill_replay == "BGDefend_G"
    replayed = step(after_defend, ReplayCard())
    assert replayed.skill_replays == 0


def test_double_tap_remains_copyable_at_matching_energy_cost():
    copier = CardDefinition("copy-last", -1, (
        Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 1, Target.SELF),
    ), card_kind=CardKind.SKILL)
    catalog = dict(CARDS)
    catalog[copier.key] = copier
    state = new_game(deck=(), cards=catalog, enemy_attack=0)
    state.hand = [DOUBLE_TAP.key, copier.key]
    after_tap = step(state, PlayCard(0))
    assert PlayCard(0, x_energy=1) in legal_actions(after_tap)
    copied = step(after_tap, PlayCard(0, x_energy=1))
    assert copied.attack_replays == 2
    assert copied.power_stacks[DOUBLE_ATTACK.key] == 2


def test_double_tap_encoder_distinguishes_copy_and_replay():
    for card in (DOUBLE_TAP, DOUBLE_TAP.upgrade):
        assert card.copyable and not card.replayable
        kinds = {token.kind for token in mechanic_tokens(card)}
        assert 294 in kinds and 32 not in kinds
