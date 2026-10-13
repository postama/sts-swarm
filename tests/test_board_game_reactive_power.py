"""Writhing Mass's Reactive power rerolls only surviving normal HP hits."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, PlayCard, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, REACTIVE
from spire_rl.game.definitions import EnemyMove


ATTACK = CardDefinition("reactive-source-test-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
ENEMY = EnemyDefinition("reactive-source-test-enemy", 5, 0,
                        moves=(
                            EnemyMove("hit", (1, 2, 3), (
                                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
                            EnemyMove("idle", (4, 5, 6), ()),
                        ), prebattle_effects=(
                            Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                   power=REACTIVE),))


def test_reactive_power_rerolls_on_nonlethal_hp_hit():
    assert POWERS[REACTIVE.key] is REACTIVE
    state = new_game(seed=4, deck=(), cards={ATTACK.key: ATTACK}, enemy=ENEMY)
    state.hand = [ATTACK.key]
    before_rng = state.rng.state
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 3
    assert after.rng.state != before_rng
    assert after.enemy_move_index == (0 if after.enemy_roll <= 3 else 1)


def test_reactive_power_does_not_reroll_blocked_or_lethal_hit():
    blocked = new_game(seed=4, deck=(), cards={ATTACK.key: ATTACK}, enemy=ENEMY)
    blocked.hand = [ATTACK.key]
    blocked.enemy_block = 2
    assert step(blocked, PlayCard(0)).rng.state == blocked.rng.state
    lethal = new_game(seed=4, deck=(), cards={ATTACK.key: ATTACK}, enemy=ENEMY)
    lethal.hand = [ATTACK.key]
    lethal.enemy_hp = 2
    assert step(lethal, PlayCard(0)).rng.state == lethal.rng.state


def test_reactive_power_encodes_trigger_and_reroll():
    tokens = mechanic_tokens(REACTIVE)
    assert any(token.trigger == Trigger.ENEMY_NONLETHAL_NORMAL_HP_LOST
               for token in tokens)
    assert any(token.effect_type == EffectType.REROLL_ENEMY_DIE for token in tokens)
