import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CopyDieAbility, DeclineTwoDieCopy,
                           Effect, EffectType, PotionDefinition,
                           PlayCard, PowerDefinition, RelicDefinition, Resource, Target,
                           Trigger, TriggeredEffect, UsePotion, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.powers import TRIGGER_ANY_DIE_ABILITY


TWO_POWER = PowerDefinition("test-two-die-copy", (
    Effect(EffectType.GRANT_DIE_COPY_TWO, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.DIE_COPY_TWO_USED, 1.0, (
        Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF),
    )),
    TriggeredEffect(Trigger.DIE_COPY_TWO_DECLINED, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF),
    )),
), max_stacks=1)
COMPATIBLE = RelicDefinition("compatible", (), die_ability_effects=(
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), die_two_compatible=True)
INCOMPATIBLE = RelicDefinition("incompatible", (), die_ability_effects=(
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
))
APPLY_TWO = PotionDefinition("apply-two", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TWO_POWER),
))
APPLY_BOTH = PotionDefinition("apply-both", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TWO_POWER),
    Effect(EffectType.APPLY_POWER, 1, Target.SELF,
           power=TRIGGER_ANY_DIE_ABILITY),
))


def test_two_copy_restricts_choices_to_compatible_relics():
    state = new_game(deck=(), relics=(COMPATIBLE, INCOMPATIBLE),
                     potions=(APPLY_TWO,), enemy_attack=0)
    pending = step(state, UsePotion(0))
    assert legal_actions(pending) == (CopyDieAbility(0), DeclineTwoDieCopy())
    copied = step(pending, CopyDieAbility(0))
    assert copied.block == 2
    assert copied.die_copy_two == 0
    assert TWO_POWER.key not in copied.power_stacks


def test_two_copy_decline_draws_one_card():
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(), cards={filler.key: filler}, relics=(COMPATIBLE,),
                     potions=(APPLY_TWO,), enemy_attack=0)
    state.draw_pile = [filler.key]
    declined = step(step(state, UsePotion(0)), DeclineTwoDieCopy())
    assert declined.hand == [filler.key]
    assert declined.die_copy_two == 0


def test_compatible_copy_uses_two_power_before_wildcard():
    state = new_game(deck=(), relics=(COMPATIBLE, INCOMPATIBLE),
                     potions=(APPLY_BOTH,), enemy_attack=0)
    pending = step(state, UsePotion(0))
    first = step(pending, CopyDieAbility(0))
    assert first.block == 2
    assert first.die_copy_two == 0
    assert first.die_copy_any == 1
    second = step(first, CopyDieAbility(1))
    assert second.block == 5
    assert second.die_copy_any == 0


def test_manual_card_play_closes_both_copy_windows_in_one_action():
    card = CardDefinition("two-window-card", 0, ())
    drawn = CardDefinition("two-window-drawn", 0, ())
    state = new_game(deck=(), cards={c.key: c for c in (card, drawn)},
                     potions=(APPLY_BOTH,), enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [drawn.key]
    pending = step(state, UsePotion(0))
    assert PlayCard(0) in legal_actions(pending)
    played = step(pending, PlayCard(0))
    assert played.hand == [drawn.key]
    assert played.block == 1
    assert not played.die_copy_any and not played.die_copy_two
    assert TWO_POWER.key not in played.power_stacks
    assert TRIGGER_ANY_DIE_ABILITY.key not in played.power_stacks


def test_two_copy_encoder_and_compatibility_validation():
    tokens = mechanic_tokens(COMPATIBLE)
    assert any(t.kind == 30 and t.amount == math.log1p(2)
               and t.resource == Resource.DIE_ROLL for t in tokens)
    assert not any(t.kind == 30 for t in mechanic_tokens(INCOMPATIBLE))
    power_tokens = mechanic_tokens(TWO_POWER)
    assert any(t.effect_type == EffectType.GRANT_DIE_COPY_TWO
               and t.resource == Resource.DIE_ABILITY for t in power_tokens)
    assert any(t.trigger == Trigger.DIE_COPY_TWO_DECLINED for t in power_tokens)
    with pytest.raises(ValueError, match="requires a die ability"):
        RelicDefinition("invalid", (), die_two_compatible=True)
