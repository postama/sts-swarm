import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType,
                           EndTurn, PlayCard,
                           PowerDefinition, Resource, Stance, Target, Trigger,
                           TriggeredEffect, new_game, step)
from spire_rl.game.engine import _resolve
from spire_rl.game.definitions import DamageKind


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


def test_stance_change_history_tracks_actual_changes_and_resets_next_turn():
    gated = CardDefinition("changed-stance-test", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               requires_stance_changed_this_turn=True),
    ))
    cards = {card.key: card for card in (CALM, gated)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [gated.key, CALM.key, CALM.key]
    assert not state.stance_changed_this_turn
    unchanged = step(state, PlayCard(0))
    assert unchanged.block == 0
    entered = step(unchanged, PlayCard(0))
    assert (entered.stance, entered.stance_changed_this_turn) == (Stance.CALM, True)
    repeated = step(entered, PlayCard(0))
    assert repeated.stance_changed_this_turn
    repeated.hand = [gated.key]
    assert step(repeated, PlayCard(0)).block == 2
    next_turn = step(repeated, EndTurn())
    assert (next_turn.stance, next_turn.stance_changed_this_turn) == (Stance.CALM, False)
    assert any(token.kind == 77 and token.resource == Resource.STANCE_CHANGED_THIS_TURN
               for token in mechanic_tokens(gated))
    assert SemanticEntityEncoder()(gated).shape == (64,)


def test_stance_change_trigger_fires_only_on_real_transition():
    power = PowerDefinition("stance-trigger-test", (), (
        TriggeredEffect(Trigger.STANCE_CHANGED, 1.0, (
            Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        ), scale_with_power_stacks=True),
    ))
    setup = CardDefinition("setup-stance-power", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=power),
    ))
    cards = {card.key: card for card in (setup, CALM, NEUTRAL)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [setup.key, CALM.key, CALM.key, NEUTRAL.key]
    powered = step(state, PlayCard(0))
    entered = step(powered, PlayCard(0))
    repeated = step(entered, PlayCard(0))
    exited = step(repeated, PlayCard(0))
    assert (powered.block, entered.block, repeated.block, exited.block) == (
        0, 2, 2, 4)
    assert (entered.stance, exited.stance, exited.energy) == (
        Stance.CALM, Stance.NEUTRAL, 5)
    assert any(token.trigger == Trigger.STANCE_CHANGED
               for token in mechanic_tokens(power))
    assert SemanticEntityEncoder()(power).shape == (64,)


def test_stance_conditional_trigger_filters_before_usage_limit():
    power = PowerDefinition("wrath-trigger-test", (), (
        TriggeredEffect(Trigger.STANCE_CHANGED, 1.0, (
            Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
        ), requires_stance=Stance.WRATH, max_triggers_per_turn=1),
    ))
    setup = CardDefinition("setup-wrath-trigger", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power),
    ))
    cards = {card.key: card for card in (setup, CALM, NEUTRAL, WRATH)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [setup.key, CALM.key, WRATH.key, NEUTRAL.key, WRATH.key]
    powered = step(state, PlayCard(0))
    calm = step(powered, PlayCard(0))
    first_wrath = step(calm, PlayCard(0))
    neutral = step(first_wrath, PlayCard(0))
    second_wrath = step(neutral, PlayCard(0))
    assert (calm.block, first_wrath.block, neutral.block,
            second_wrath.block) == (0, 2, 2, 2)
    assert any(token.kind == 80 and token.resource == Resource.PLAYER_STANCE
               and token.stance == Stance.WRATH for token in mechanic_tokens(power))
    assert SemanticEntityEncoder()(power).shape == (64,)


def test_wrath_power_bonus_applies_to_normal_damage_before_block_and_weak():
    power = PowerDefinition("wrath-damage-test", (),
                            wrath_normal_damage_bonus_per_stack=1)
    attack = CardDefinition("wrath-damage-attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    cards = {attack.key: attack}
    state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
    state.stance = Stance.WRATH
    state.enemy_block = 2
    state.player_weak = 1
    state.hand = [attack.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=power))
    attacked = step(state, PlayCard(0))
    assert (attacked.enemy_hp, attacked.enemy_block) == (8, 0)
    assert state.enemy_hp == 10

    non_attack = state.clone()
    non_attack.enemy_block = 0
    _resolve(non_attack, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    assert non_attack.enemy_hp == 5
    thorns = state.clone()
    thorns.enemy_block = 0
    _resolve(thorns, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
                            damage_kind=DamageKind.THORNS))
    assert thorns.enemy_hp == 8

    tokens = mechanic_tokens(power)
    assert any(token.kind == 81 and token.resource == Resource.PLAYER_STANCE
               and token.stance == Stance.WRATH and
               token.damage_kind == DamageKind.NORMAL and
               token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert SemanticEntityEncoder()(power).shape == (64,)
