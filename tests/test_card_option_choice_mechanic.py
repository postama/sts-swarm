import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseCardOption, Effect,
                           EffectType, IllegalAction, PlayCard, PlayQueuedCard,
                           Target, legal_actions, new_game, step)


BLOCK = CardDefinition("block_option", 0, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)
MIRACLES = CardDefinition("miracle_option", 0, (
    Effect(EffectType.GAIN_MIRACLES, 4, Target.SELF),
), playable=False, card_kind=CardKind.STATUS)
CHOICE = CardDefinition("choice_fixture", 0, (
    Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
           options=(BLOCK, MIRACLES)),
), exhaust=True)


def test_choice_defers_other_actions_and_resolves_only_selected_option():
    state = new_game(deck=(), cards={CHOICE.key: CHOICE})
    state.hand = [CHOICE.key]
    pending = step(state, PlayCard(0))
    assert pending.exhaust_pile == [CHOICE.key]
    assert legal_actions(pending) == (ChooseCardOption(0), ChooseCardOption(1))
    assert pending.clone().pending_card_options == (BLOCK, MIRACLES)
    with pytest.raises(IllegalAction):
        step(pending, PlayCard(0))
    chosen = step(pending, ChooseCardOption(0))
    assert (chosen.block, chosen.miracles) == (3, 0)
    assert chosen.pending_card_options == ()
    assert pending.block == 0


def test_choice_preserves_miracle_overflow_rule_for_manual_and_autoplay():
    state = new_game(deck=(), cards={CHOICE.key: CHOICE})
    state.hand = [CHOICE.key]
    state.miracles = 5
    manual = step(step(state, PlayCard(0)), ChooseCardOption(1))
    assert (manual.miracles, manual.energy) == (5, 6)
    queued = new_game(deck=(), cards={CHOICE.key: CHOICE})
    queued.miracles = 5
    queued.autoplay_queue = (CHOICE.key,)
    queued.autoplay_exhaust_queue = (False,)
    queued = step(queued, PlayQueuedCard())
    assert queued.pending_card_options_autoplay
    queued = step(queued, ChooseCardOption(1))
    assert (queued.miracles, queued.energy) == (5, 3)


def test_choice_model_tokens_include_all_option_mechanics():
    tokens = mechanic_tokens(CHOICE)
    assert any(token.kind == 115 for token in tokens)
    assert sum(token.kind == 116 for token in tokens) == 2
    assert any(token.effect_type == EffectType.GAIN_BLOCK for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_MIRACLES for token in tokens)
    assert SemanticEntityEncoder()(CHOICE).shape == (64,)


def test_choice_option_can_gain_fixed_block_without_dexterity():
    fixed = CardDefinition("fixed_block_option", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF, ignore_card_dexterity=True),
    ), playable=False, card_kind=CardKind.STATUS)
    scaling = CardDefinition("scaling_block_option", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), playable=False, card_kind=CardKind.STATUS)
    choice = CardDefinition("block_choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(fixed, scaling)),
    ))
    state = new_game(deck=(), cards={choice.key: choice})
    state.hand = [choice.key]
    state.player_dexterity = 2
    pending = step(state, PlayCard(0))
    assert step(pending, ChooseCardOption(0)).block == 2
    assert step(pending, ChooseCardOption(1)).block == 4
    kinds = {token.kind for token in mechanic_tokens(choice)}
    assert {119, 120} <= kinds
    assert SemanticEntityEncoder()(choice).shape == (64,)


def test_fixed_block_flag_only_applies_to_player_block():
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY,
               ignore_card_dexterity=True)


def test_status_option_can_calculate_damage_with_attack_modifiers():
    attack_option = CardDefinition("attack_scaled_option", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ), playable=False, card_kind=CardKind.STATUS,
        option_damage_uses_attack_modifiers=True)
    choice = CardDefinition("attack_choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(attack_option,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice}, enemy_hp=10)
    state.hand = [choice.key]
    state.player_strength = 2
    result = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert result.enemy_hp == 6
    assert attack_option.kind == CardKind.STATUS
    assert any(token.kind == 121 for token in mechanic_tokens(choice))
    assert SemanticEntityEncoder()(choice).shape == (64,)


def test_attack_scaled_option_requires_unplayable_normal_damage():
    with pytest.raises(ValueError):
        CardDefinition("bad_option", 0, (
            Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
        ), playable=False, option_damage_uses_attack_modifiers=True)
