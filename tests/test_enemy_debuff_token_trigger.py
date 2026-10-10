import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, RelicDefinition, Resource, Target,
                           Trigger, TriggeredEffect, new_game, step)
from spire_rl.game.definitions import DamageKind


POWER = PowerDefinition("token-response", (), triggered_effects=(
    TriggeredEffect(Trigger.ENEMY_DEBUFF_TOKENS_APPLIED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, scale_with_trigger_amount=True),
))
GRANT = CardDefinition("grant-token-response", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True)
WEAK = CardDefinition("apply-weak", 0, (
    Effect(EffectType.APPLY_WEAK, 2, Target.ENEMY),
))
VULNERABLE = CardDefinition("apply-vulnerable", 0, (
    Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),
))
POISON = CardDefinition("apply-poison", 0, (
    Effect(EffectType.APPLY_POISON, 3, Target.ENEMY),
))
DOUBLE_POISON = CardDefinition("double-poison", 0, (
    Effect(EffectType.MULTIPLY_POISON, 2, Target.ENEMY),
))
PLAYER_WEAK = CardDefinition("player-weak", 0, (
    Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),
))
CARDS = {card.key: card for card in
         (GRANT, WEAK, VULNERABLE, POISON, DOUBLE_POISON, PLAYER_WEAK)}


def _powered():
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [GRANT.key]
    return step(state, PlayCard(0))


def test_token_trigger_scales_with_applied_tokens_and_power_stacks():
    state = _powered()
    state.enemy_block = 2
    for card, hp in ((WEAK, 28), (VULNERABLE, 26),
                     (POISON, 20), (DOUBLE_POISON, 14)):
        state.hand = [card.key]
        state = step(state, PlayCard(0))
        assert state.enemy_hp == hp
    assert (state.enemy_weak, state.enemy_vulnerable, state.enemy_poison) == (2, 1, 6)


def test_only_new_enemy_tokens_trigger_damage():
    state = _powered()
    state.enemy_weak = 3
    state.enemy_poison = 29
    for card in (WEAK, PLAYER_WEAK):
        state.hand = [card.key]
        state = step(state, PlayCard(0))
        assert state.enemy_hp == 30
    state.hand = [POISON.key]
    after = step(state, PlayCard(0))
    assert after.enemy_poison == 30
    assert after.enemy_hp == 28


def test_trigger_amount_scaling_is_available_to_relics_and_encoder():
    relic = RelicDefinition("token-relic", (
        TriggeredEffect(Trigger.ENEMY_DEBUFF_TOKENS_APPLIED, 1.0, (
            Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        ), scale_with_trigger_amount=True),
    ))
    state = new_game(deck=(), cards={WEAK.key: WEAK}, relics=(relic,),
                     enemy_hp=30, enemy_attack=0)
    state.hand = [WEAK.key]
    assert step(state, PlayCard(0)).block == 2
    tokens = mechanic_tokens(POWER)
    assert any(token.trigger == Trigger.ENEMY_DEBUFF_TOKENS_APPLIED for token in tokens)
    assert any(token.resource == Resource.ENEMY_DEBUFF_TOKENS for token in tokens)
    with pytest.raises(ValueError, match="trigger amount scaling"):
        TriggeredEffect(Trigger.END_TURN, 1.0, (), scale_with_trigger_amount=True)
