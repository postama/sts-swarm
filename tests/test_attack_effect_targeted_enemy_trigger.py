"""Attack targeting is distinct from dealing normal damage."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget, Effect,
                           EffectType, EnemyDefinition, PlayCard, PowerDefinition,
                           Target, Trigger, TriggeredEffect, new_game, step)
from spire_rl.game.engine import _resolve


RESPONSE = PowerDefinition("targeted-attack-response", (), (
    TriggeredEffect(Trigger.ATTACK_EFFECT_TARGETED_ENEMY, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
    )),
))
ATTACK = CardDefinition("debuff-attack", 0, (
    Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("debuff-skill", 0, (
    Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
), card_kind=CardKind.SKILL)
SELF_ATTACK = CardDefinition("self-only-attack", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), card_kind=CardKind.ATTACK)
CHOSEN_ATTACK = CardDefinition("chosen-debuff-attack", 0, (
    Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY),
), card_kind=CardKind.ATTACK)


def test_targeted_attack_event_does_not_require_damage():
    cards = {card.key: card for card in (ATTACK, SKILL, SELF_ATTACK)}
    state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
    state.hand = [SKILL.key, SELF_ATTACK.key, ATTACK.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=RESPONSE))
    after_skill = step(state, PlayCard(0))
    after_self_attack = step(after_skill, PlayCard(0))
    after_attack = step(after_self_attack, PlayCard(0))
    assert (after_skill.enemy_block, after_self_attack.enemy_block) == (0, 0)
    assert (after_attack.enemy_hp, after_attack.enemy_block,
            after_attack.enemy_weak) == (10, 1, 2)
    assert any(token.trigger == Trigger.ATTACK_EFFECT_TARGETED_ENEMY
               for token in mechanic_tokens(RESPONSE))


def test_chosen_target_fires_only_for_selected_enemy():
    enemies = (EnemyDefinition("first", 10, 0),
               EnemyDefinition("second", 10, 0, prebattle_effects=(
                   Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                          power=RESPONSE),)))
    state = new_game(deck=(), cards={CHOSEN_ATTACK.key: CHOSEN_ATTACK},
                     enemies=enemies)
    state.hand = [CHOSEN_ATTACK.key]
    pending = step(state, PlayCard(0))
    assert pending.enemy_members[1].block == 0
    chosen = step(pending, ChooseEnemyTarget(1))
    assert chosen.enemy_members[1].block == 1
    assert chosen.enemy_members[0].block == 0
