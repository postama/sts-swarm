import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Stance, Target, new_game, step)


WRATH = CardDefinition("enter-wrath-test", 0, (
    Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.WRATH),
))
CALM = CardDefinition("enter-calm-test", 0, (
    Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.CALM),
))
NEUTRAL = CardDefinition("enter-neutral-test", 0, (
    Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.NEUTRAL),
))
ATTACK = CardDefinition("stance-attack-test", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
))
CARDS = {card.key: card for card in (WRATH, CALM, NEUTRAL, ATTACK)}


def test_wrath_adds_one_to_normal_attack_and_damages_player_at_end_turn():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [WRATH.key, ATTACK.key]
    entered = step(state, PlayCard(0))
    assert entered.stance == Stance.WRATH
    attacked = step(entered, PlayCard(0))
    assert attacked.enemy_hp == 8
    ended = step(attacked, EndTurn())
    assert (ended.stance, ended.player_hp) == (Stance.WRATH, state.player_hp - 1)


def test_wrath_end_turn_damage_uses_block():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = Stance.WRATH
    state.block = 1
    ended = step(state, EndTurn())
    assert (ended.player_hp, ended.block) == (state.player_hp, 0)


def test_calm_grants_two_energy_on_exit_only_and_obeys_cap():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [CALM.key, CALM.key, NEUTRAL.key]
    state.energy = 2
    first = step(state, PlayCard(0))
    repeated = step(first, PlayCard(0))
    assert (first.stance, repeated.energy) == (Stance.CALM, 2)
    exited = step(repeated, PlayCard(0))
    assert (exited.stance, exited.energy) == (Stance.NEUTRAL, 4)


def test_stance_change_and_consequences_are_encoded():
    wrath_tokens = mechanic_tokens(WRATH)
    assert any(token.effect_type == EffectType.CHANGE_STANCE
               and token.resource == Resource.PLAYER_STANCE
               and token.stance == Stance.WRATH for token in wrath_tokens)
    assert any(token.kind == 73 for token in wrath_tokens)
    assert any(token.kind == 74 for token in wrath_tokens)
    assert any(token.kind == 75 for token in mechanic_tokens(CALM))
    assert SemanticEntityEncoder()(WRATH).shape == (64,)
    with pytest.raises(ValueError, match="stance change"):
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF)


def test_stance_exclusion_executes_and_encodes_as_distinct_condition():
    gated = CardDefinition("not-calm-test", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               excludes_stance=Stance.CALM),
    ))
    state = new_game(deck=(), cards={gated.key: gated}, enemy_attack=0)
    state.hand = [gated.key]
    assert step(state, PlayCard(0)).block == 2
    calm = state.clone()
    calm.stance = Stance.CALM
    assert step(calm, PlayCard(0)).block == 0
    tokens = mechanic_tokens(gated)
    assert any(token.kind == 76 and token.resource == Resource.PLAYER_STANCE
               and token.stance == Stance.CALM for token in tokens)
    assert SemanticEntityEncoder()(gated).shape == (64,)
    with pytest.raises(ValueError, match="require and exclude"):
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               requires_stance=Stance.CALM, excludes_stance=Stance.CALM)
