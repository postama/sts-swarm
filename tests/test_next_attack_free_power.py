import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Resource, Target,
                           legal_actions, new_game, step)


ATTACK_FREE = PowerDefinition("attack-free", (
    Effect(EffectType.GRANT_NEXT_ATTACK_FREE, 1, Target.SELF),
), max_stacks=1, expires_after_end_turn=True)
ANY_FREE = PowerDefinition("any-free", (
    Effect(EffectType.GRANT_NEXT_CARD_FREE, 1, Target.SELF),
), max_stacks=1, expires_after_end_turn=True)
GRANT_ATTACK = CardDefinition("grant-attack-free", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ATTACK_FREE),
))
GRANT_ANY = CardDefinition("grant-any-free", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ANY_FREE),
))
ATTACK = CardDefinition("costly-attack", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("costly-skill", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), card_kind=CardKind.SKILL)
CARDS = {card.key: card for card in (GRANT_ATTACK, GRANT_ANY, ATTACK, SKILL)}


def _powered_state():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT_ATTACK.key]
    return step(state, PlayCard(0))


def test_attack_waiver_ignores_skill_then_waives_attack():
    powered = _powered_state()
    powered.hand = [SKILL.key, ATTACK.key]
    powered.energy = 0
    assert PlayCard(0) not in legal_actions(powered)
    assert PlayCard(1) in legal_actions(powered)
    attacked = step(powered, PlayCard(1))
    assert attacked.enemy_hp == 8
    assert attacked.energy == 0
    assert ATTACK_FREE.key not in attacked.power_stacks


def test_attack_waiver_survives_paid_skill_and_expires_at_turn_end():
    powered = _powered_state()
    powered.hand = [SKILL.key]
    skilled = step(powered, PlayCard(0))
    assert skilled.energy == powered.energy - 2
    assert skilled.block == 2
    assert skilled.power_stacks[ATTACK_FREE.key] == 1
    assert ATTACK_FREE.key not in step(skilled, EndTurn()).power_stacks


def test_both_waivers_are_consumed_by_same_attack():
    powered = _powered_state()
    powered.hand = [GRANT_ANY.key]
    both = step(powered, PlayCard(0))
    assert both.power_stacks[ATTACK_FREE.key] == 1
    assert both.power_stacks[ANY_FREE.key] == 1
    both.hand = [ATTACK.key]
    played = step(both, PlayCard(0))
    assert ATTACK_FREE.key not in played.power_stacks
    assert ANY_FREE.key not in played.power_stacks


def test_attack_waiver_encoder_identifies_card_cost_and_attack():
    token = next(token for token in mechanic_tokens(ATTACK_FREE) if token.effect_type)
    assert token.effect_type == EffectType.GRANT_NEXT_ATTACK_FREE
    assert token.resource == Resource.CARD_COST
    assert token.card_kind == CardKind.ATTACK
    with pytest.raises(ValueError, match="next-Attack cost waiver"):
        Effect(EffectType.GRANT_NEXT_ATTACK_FREE, 1, Target.ENEMY)
