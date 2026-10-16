"""Attack HP loss is distinct from blocked damage, skills, and Poison."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)
from spire_rl.game.engine import _resolve


ANGRY = PowerDefinition("test_angry", (), (
    TriggeredEffect(Trigger.ENEMY_ATTACK_HP_LOST, 1.0, (
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    )),
), max_stacks=1)
ATTACK = CardDefinition("attack_hp_loss", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("skill_hp_loss", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.SKILL)


def test_only_unblocked_normal_attack_hp_loss_triggers_strength():
    state = new_game(deck=(), cards={card.key: card for card in (ATTACK, SKILL)},
                     enemy_hp=10, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ANGRY))
    state.enemy_block = 1
    state.hand = [ATTACK.key, SKILL.key, ATTACK.key]
    blocked = step(state, PlayCard(0))
    assert (blocked.enemy_hp, blocked.enemy_strength) == (10, 0)
    skill = step(blocked, PlayCard(0))
    assert (skill.enemy_hp, skill.enemy_strength) == (9, 0)
    attacked = step(skill, PlayCard(0))
    assert (attacked.enemy_hp, attacked.enemy_strength) == (8, 1)
    _resolve(attacked, Effect(EffectType.APPLY_POISON, 1, Target.ENEMY))
    poisoned = step(attacked, EndTurn())
    assert poisoned.enemy_strength == 1


def test_attack_hp_loss_trigger_is_visible_to_encoder():
    assert any(token.trigger == Trigger.ENEMY_ATTACK_HP_LOST
               for token in mechanic_tokens(ANGRY))
