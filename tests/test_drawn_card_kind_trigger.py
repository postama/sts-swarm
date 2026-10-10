import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           PotionDefinition, PowerDefinition, Target, Trigger,
                           TriggeredEffect, UsePotion, new_game, step)
from spire_rl.game.engine import _resolve
from spire_rl.game.definitions import DamageKind


POWER = PowerDefinition("status-draw", (), (
    TriggeredEffect(Trigger.CARD_DRAW, 1.0,
                    (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),),
                    scale_with_power_stacks=True, defer_to_action_end=True,
                    drawn_card_kinds=(CardKind.STATUS,)),
))
POTION = PotionDefinition("draw-two", (Effect(EffectType.DRAW_CARDS, 2, Target.SELF),))
CARDS = {key: CardDefinition(key, 0, (),
                             card_kind=(CardKind.STATUS if key == "status" else
                                        CardKind.CURSE if key == "curse" else
                                        CardKind.SKILL))
         for key in ("status", "curse", "normal", "extra1", "extra2")}


def test_status_draw_triggers_after_current_draw_batch_and_scales_with_stacks():
    state = new_game(deck=(), cards=CARDS, potions=(POTION,), enemy_attack=0)
    state.draw_pile = ["extra2", "extra1", "normal", "status"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER))
    after = step(state, UsePotion(0))
    assert after.hand == ["status", "normal", "extra1", "extra2"]
    assert after.draw_pile == []
    assert state.hand == []


def test_non_status_card_does_not_trigger_extra_draw():
    state = new_game(deck=(), cards=CARDS, potions=(POTION,), enemy_attack=0)
    state.draw_pile = ["extra2", "extra1", "curse", "normal"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    after = step(state, UsePotion(0))
    assert after.hand == ["normal", "curse"]
    assert after.draw_pile == ["extra2", "extra1"]


def test_drawn_card_kind_is_semantic_and_only_valid_for_draw_trigger():
    tokens = mechanic_tokens(POWER)
    assert any(token.trigger == Trigger.CARD_DRAW for token in tokens)
    assert any(token.kind == 52 and token.card_kind == CardKind.STATUS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(POWER).shape == (16,)
    with pytest.raises(ValueError, match="drawn-card condition"):
        TriggeredEffect(Trigger.END_TURN, 1.0, (),
                        drawn_card_kinds=(CardKind.STATUS,))


def test_multiple_drawn_card_kinds_are_alternatives_with_stable_encoding():
    damage = (Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES,
                     damage_kind=DamageKind.THORNS),)
    trigger = TriggeredEffect(Trigger.CARD_DRAW, 1.0, damage,
                              drawn_card_kinds=(CardKind.CURSE, CardKind.STATUS),
                              defer_to_action_end=True)
    reversed_trigger = TriggeredEffect(Trigger.CARD_DRAW, 1.0, damage,
                                       drawn_card_kinds=(CardKind.STATUS, CardKind.CURSE),
                                       defer_to_action_end=True)
    power = PowerDefinition("status-or-curse", (), (trigger,))
    assert mechanic_tokens(power) == mechanic_tokens(
        PowerDefinition("renamed", (), (reversed_trigger,)))
    assert {token.card_kind for token in mechanic_tokens(power)
            if token.kind == 52} == {CardKind.STATUS, CardKind.CURSE}
    assert any(token.kind == 53 for token in mechanic_tokens(power))
    state = new_game(deck=(), cards=CARDS, potions=(POTION,), enemy_attack=0)
    state.draw_pile = ["extra1", "curse", "status"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power))
    after = step(state, UsePotion(0))
    assert after.enemy_hp == state.enemy_hp - 4
    assert after.hand == ["status", "curse"]
    assert after.draw_pile == ["extra1"]
