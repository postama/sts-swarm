"""Flight caps normal damage independently for each hit."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.powers import FLIGHT, POWERS
from spire_rl.game.definitions import EnemyDefinition


ATTACK = CardDefinition("test-flight-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),
), card_kind=CardKind.ATTACK)
ENEMY = EnemyDefinition("test-flight-enemy", 5, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=FLIGHT),))


def test_flight_caps_each_hit_after_attack_modifiers():
    state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy=ENEMY)
    state.player_strength = 2
    state.hand = [ATTACK.key]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 3
    assert state.enemy_hp == 5


def test_flight_caps_before_block_is_consumed_for_each_hit():
    state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy=ENEMY)
    state.enemy_block = 1
    state.hand = [ATTACK.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, 4)


def test_flight_is_registered_with_one_damage_cap():
    assert POWERS[FLIGHT.key] is FLIGHT
    assert FLIGHT.incoming_normal_damage_cap == 1
    assert any(token.kind == 108 for token in mechanic_tokens(FLIGHT))
