"""Persistent and combat Orb slot floors use the same mechanic and resource."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, RelicDefinition,
                           Resource, Target, Trigger, TriggeredEffect,
                           begin_combat, equip_relic, new_game, new_run)

FLOOR = Effect(EffectType.ENSURE_MIN_ORB_SLOTS, 2, Target.SELF)
SLOTS = RelicDefinition("test-orb-slot-floor", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (FLOOR,)),
), passive_effects=(FLOOR,))


def test_orb_slot_floor_persists_from_equip_into_combat() -> None:
    run = new_run((), {}, player_hp=10, orb_slots=0)
    equipped = equip_relic(run, SLOTS)
    assert equipped.orb_slots == 2
    assert run.orb_slots == 0
    combat = begin_combat(equipped, EnemyDefinition("dummy", 5, 0))
    assert combat.orb_slots == 2
    assert new_game(deck=(), enemy_attack=0, orb_slots=0,
                    relics=(SLOTS,)).orb_slots == 2


def test_orb_slot_floor_never_reduces_existing_slots() -> None:
    run = new_run((), {}, player_hp=10, orb_slots=3)
    assert equip_relic(run, SLOTS).orb_slots == 3
    assert new_game(deck=(), enemy_attack=0, orb_slots=3,
                    relics=(SLOTS,)).orb_slots == 3


def test_minimum_and_increase_share_typed_orb_slot_input() -> None:
    tokens = mechanic_tokens(SLOTS)
    assert any(token.effect_type == EffectType.ENSURE_MIN_ORB_SLOTS
               and token.resource == Resource.ORB_SLOTS
               and token.amount == math.log1p(2) for token in tokens)
    increased = RelicDefinition("test-orb-slot-increase", (), passive_effects=(
        Effect(EffectType.INCREASE_ORB_SLOTS, 1, Target.SELF),
    ))
    assert any(token.effect_type == EffectType.INCREASE_ORB_SLOTS
               and token.resource == Resource.ORB_SLOTS
               for token in mechanic_tokens(increased))
    with pytest.raises(ValueError, match="minimum Orb slots"):
        Effect(EffectType.ENSURE_MIN_ORB_SLOTS, 0, Target.SELF)
    with pytest.raises(ValueError, match="minimum Orb slots"):
        Effect(EffectType.ENSURE_MIN_ORB_SLOTS, 2, Target.ENEMY)
