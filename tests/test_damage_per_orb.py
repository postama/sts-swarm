import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, OrbDefinition, PlayCard,
                           Resource, Target, new_game, step)


FROST = OrbDefinition("frost-test", (), ())
LIGHTNING = OrbDefinition("lightning-test", (), ())
ATTACK = CardDefinition("orb-hit-attack", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_ORB, 2, Target.ENEMY,
           orb=FROST, extra_orb_hits=1, snapshot_before_effects=True),
))


def test_orb_hits_count_matching_orbs_plus_extra_and_respect_block():
    state = new_game(deck=(ATTACK.key,), cards={ATTACK.key: ATTACK}, hand_size=1,
                     orb_slots=3)
    state.hand = [ATTACK.key]
    state.orbs = [FROST, LIGHTNING, FROST]
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 5
    assert result.enemy_block == 0


def test_zero_orb_hits_still_consume_attack_statuses():
    attack = CardDefinition("zero-orb-hits", 1, (
        Effect(EffectType.DEAL_DAMAGE_PER_ORB, 2, Target.ENEMY),
    ))
    state = new_game(deck=(attack.key,), cards={attack.key: attack}, hand_size=1)
    state.hand = [attack.key]
    state.enemy_vulnerable = 1
    state.player_weak = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp
    assert result.enemy_vulnerable == 0
    assert result.player_weak == 0


def test_orb_hit_damage_is_snapshotted_before_other_effects():
    attack = CardDefinition("snapshotted-orb-hits", 1, (
        Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE_PER_ORB, 1, Target.ENEMY,
               snapshot_before_effects=True),
    ))
    state = new_game(deck=(attack.key,), cards={attack.key: attack}, hand_size=1,
                     orb_slots=2)
    state.hand = [attack.key]
    state.orbs = [FROST, LIGHTNING]
    result = step(state, PlayCard(0))
    assert result.player_strength == 2
    assert result.enemy_hp == state.enemy_hp - 2


def test_orb_hit_mechanics_are_typed_model_inputs():
    token = next(t for t in mechanic_tokens(ATTACK) if t.effect_type)
    assert token.effect_type == EffectType.DEAL_DAMAGE_PER_ORB
    assert token.resource == Resource.ORBS_IN_PLAY
    assert token.extra_orb_hits > 0
    assert token.snapshot_before_effects == 1
    assert any(t.entity_type == 5 for t in mechanic_tokens(ATTACK))
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(ATTACK).shape == (16,)
    with pytest.raises(ValueError, match="Orb-scaled damage"):
        Effect(EffectType.DEAL_DAMAGE_PER_ORB, 1, Target.SELF)
