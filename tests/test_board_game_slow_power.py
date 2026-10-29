"""Board-game Slow adds one damage to normal Attacks received."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, SLOW


ATTACK = CardDefinition("slow_test_attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    card_kind=CardKind.ATTACK)
SKILL = CardDefinition("slow_test_skill", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    card_kind=CardKind.SKILL)
ENEMY = EnemyDefinition("slow_test_enemy", 10, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SLOW),))


def test_slow_applies_on_normal_attack_and_stays_at_one_stack():
    state = new_game(deck=(), cards={ATTACK.key: ATTACK}, enemy=ENEMY)
    state.hand = [ATTACK.key]
    assert state.enemy_power_stacks[SLOW.key] == 1
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 7


def test_slow_printed_rule_does_not_boost_damage_from_skill():
    state = new_game(deck=(), cards={SKILL.key: SKILL}, enemy=ENEMY)
    state.hand = [SKILL.key]
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 8
    assert played.enemy_power_stacks[SLOW.key] == 1


def test_slow_is_registered_with_damage_and_enemy_hp_inputs():
    assert POWERS[SLOW.key] is SLOW
    tokens = mechanic_tokens(SLOW)
    assert any(token.kind == 106 and token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.ENEMY_HP for token in tokens)
