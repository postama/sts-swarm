from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import DISTRACTION, POWERS


GRANT = CardDefinition("grant-distraction", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=DISTRACTION),
), power=True)
WEAK = CardDefinition("weak-distraction", 0, (
    Effect(EffectType.APPLY_WEAK, 2, Target.ENEMY),
))
POISON = CardDefinition("poison-distraction", 0, (
    Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),
))
CARDS = {card.key: card for card in (GRANT, WEAK, POISON)}


def test_distraction_grants_block_once_per_turn_not_per_token():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, WEAK.key, POISON.key]
    powered = step(state, PlayCard(0))
    first = step(powered, PlayCard(0))
    second = step(first, PlayCard(0))
    assert (first.block, second.block) == (2, 2)
    next_turn = step(second, EndTurn())
    next_turn.hand = [POISON.key]
    assert step(next_turn, PlayCard(0)).block == 2


def test_distraction_source_keeps_base_block_when_power_stacks():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, GRANT.key, WEAK.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[DISTRACTION.key] == 4
    assert step(powered, PlayCard(0)).block == 2


def test_distraction_power_is_registered_and_encodes_limit():
    assert POWERS[DISTRACTION.key] is DISTRACTION
    tokens = mechanic_tokens(DISTRACTION)
    assert any(token.trigger == Trigger.ENEMY_DEBUFF_TOKENS_APPLIED for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK for token in tokens)
    assert any(token.resource == Resource.TRIGGER_USES_THIS_TURN for token in tokens)


def test_distraction_requires_a_token_added_before_using_turn_trigger():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, WEAK.key, POISON.key]
    state.enemy_weak = 3
    powered = step(state, PlayCard(0))
    capped = step(powered, PlayCard(0))
    assert capped.block == 0
    added = step(capped, PlayCard(0))
    assert (added.enemy_poison, added.block) == (1, 2)

    effects = [token for token in mechanic_tokens(DISTRACTION)
               if token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK]
    assert len(effects) == 1
    assert effects[0].amount == log1p(2)
