from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PotionDefinition, PowerDefinition, Target, Trigger,
                           TriggeredEffect, UsePotion, new_game, step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.engine import _resolve


VENOM = PowerDefinition("test-normal-attack-venom", (), (
    TriggeredEffect(Trigger.PLAYER_NORMAL_ATTACK, 1.0, (
        Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),
    ), scale_with_power_stacks=True, requires_living_enemy=True,
        defer_to_action_end=True),
))
GRANT = PotionDefinition("test-venom-grant", (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=VENOM),
))
TWO_HITS = CardDefinition("test-two-hit-venom", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
           bonus_if_enemy_poisoned=2),
))


def test_normal_attack_trigger_queues_poison_until_card_finishes():
    state = new_game(deck=(), cards={TWO_HITS.key: TWO_HITS},
                     potions=(GRANT,), enemy_hp=20, enemy_attack=0)
    state.hand = [TWO_HITS.key]
    powered = step(state, UsePotion(0))
    result = step(powered, PlayCard(0))
    assert (result.enemy_hp, result.enemy_poison) == (18, 4)
    assert result.deferred_effects == []
    assert powered.enemy_poison == 0


def test_blocked_normal_attack_triggers_but_nonattack_and_thorns_do_not():
    state = new_game(deck=(), cards={TWO_HITS.key: TWO_HITS},
                     potions=(GRANT,), enemy_hp=20, enemy_attack=0)
    powered = step(state, UsePotion(0))
    powered.enemy_block = 2
    powered.hand = [TWO_HITS.key]
    result = step(powered, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block, result.enemy_poison) == (20, 0, 4)
    _resolve(result, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY), attack=False)
    _resolve(result, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
                            damage_kind=DamageKind.THORNS), attack=True)
    assert (result.enemy_hp, result.enemy_poison, result.deferred_effects) == (18, 4, [])


def test_normal_attack_trigger_and_deferred_timing_are_encoded():
    tokens = mechanic_tokens(VENOM)
    assert any(token.trigger == Trigger.PLAYER_NORMAL_ATTACK for token in tokens)
    assert any(token.kind == 40 for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON for token in tokens)
    assert SemanticEntityEncoder()(VENOM).shape == (64,)
