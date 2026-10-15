"""Attached cards occupy an enemy until its death effect resolves."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, PowerDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)
from spire_rl.game.definitions import DamageKind


DEATH_BLAST = PowerDefinition("test_attached_blast", (), (
    TriggeredEffect(Trigger.ENEMY_DEFEATED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY_ROW,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, requires_other_living_enemy=True),
))
ATTACH = CardDefinition("test_attach", 1, (
    Effect(EffectType.ATTACH_CARD_TO_ENEMY, 6, Target.ENEMY,
           power=DEATH_BLAST),
))
STRIKE = CardDefinition("test_attachment_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))


def _state():
    state = new_game(deck=(), cards={ATTACH.key: ATTACH, STRIKE.key: STRIKE},
                     enemies=(EnemyDefinition("owner", 3, 0),
                              EnemyDefinition("same_row", 9, 0),
                              EnemyDefinition("other_row", 9, 0)),
                     enemy_rows=(0, 0, 1))
    state.hand = [ATTACH.key]
    return state


def test_attachment_stays_with_enemy_then_damages_row_and_discards():
    attached = step(_state(), PlayCard(0))
    assert attached.enemy_attached_cards == [(DEATH_BLAST.key, ATTACH.key)]
    assert ATTACH.key not in attached.discard_pile
    attached.switch_enemy(1)
    attached.enemy_block = 2
    attached.switch_enemy(0)
    attached.hand = [STRIKE.key]
    result = step(attached, PlayCard(0))
    assert result.enemy_hp == 0
    assert result.enemy_attached_cards == []
    assert result.discard_pile.count(ATTACH.key) == 1
    result.switch_enemy(1)
    assert (result.enemy_hp, result.enemy_block) == (5, 0)
    result.switch_enemy(2)
    assert result.enemy_hp == 9


def test_second_copy_cannot_attach_same_power_to_another_enemy():
    attached = step(_state(), PlayCard(0))
    attached.hand = [ATTACH.key]
    second = step(attached, PlayCard(0, enemy_index=1))
    assert second.discard_pile.count(ATTACH.key) == 1
    second.switch_enemy(1)
    assert second.enemy_attached_cards == []


def test_attachment_model_input_exposes_damage_amount_and_death_timing():
    tokens = mechanic_tokens(ATTACH)
    assert any(token.effect_type == EffectType.ATTACH_CARD_TO_ENEMY
               and token.target == Target.ENEMY and token.amount == math.log1p(6)
               for token in tokens)
    assert any(token.trigger == Trigger.ENEMY_DEFEATED for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY_ROW for token in tokens)
