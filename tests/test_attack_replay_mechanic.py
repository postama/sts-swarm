import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PotionDefinition, PowerDefinition, Resource, Target,
                           Trigger, TriggeredEffect, UsePotion, new_game, step)


REPLAY = PowerDefinition("test-attack-replay", (
    Effect(EffectType.GRANT_ATTACK_REPLAY, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.CLEAR_ATTACK_REPLAY, 0, Target.SELF),
    )),
))
POTION = PotionDefinition("grant-replay", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=REPLAY),
))
ATTACK = CardDefinition("test-attack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
))
UNCOPYABLE = CardDefinition("test-uncopyable", 1, ATTACK.effects, copyable=False)
NONREPLAYABLE = CardDefinition("test-nonreplayable", 1, ATTACK.effects,
                               replayable=False)
SKILL = CardDefinition("test-skill", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))


def _pending(cards=(ATTACK,)):
    state = new_game(deck=(), cards={card.key: card for card in
                                  (ATTACK, UNCOPYABLE, NONREPLAYABLE, SKILL)},
                     potions=(POTION,), enemy_hp=10, enemy_attack=0)
    state.hand = [card.key for card in cards]
    return step(state, UsePotion(0))


def test_replay_plays_attack_twice_for_one_energy_and_one_card():
    pending = _pending()
    pending.enemy_block = 1
    pending.player_strength = 1
    pending.player_weak = 1
    pending.enemy_vulnerable = 1
    played = step(pending, PlayCard(0))
    assert (played.enemy_block, played.enemy_hp) == (0, 7)
    assert played.energy == pending.energy - 1
    assert (played.cards_played_this_turn, played.attacks_played_this_turn) == (2, 2)
    assert (played.player_weak, played.enemy_vulnerable) == (0, 0)
    assert played.discard_pile == [ATTACK.key]
    assert played.attack_replays == 0
    assert REPLAY.key not in played.power_stacks
    assert pending.attack_replays == 1


def test_replay_waits_for_copyable_attack_and_expires_at_turn_end():
    pending = _pending((SKILL, UNCOPYABLE, ATTACK))
    after_skill = step(pending, PlayCard(0))
    after_uncopyable = step(after_skill, PlayCard(0))
    assert (after_skill.block, after_skill.attack_replays) == (1, 1)
    assert (after_uncopyable.enemy_hp, after_uncopyable.attack_replays) == (9, 1)
    replayed = step(after_uncopyable, PlayCard(0))
    assert (replayed.enemy_hp, replayed.attack_replays) == (7, 0)
    remaining = step(_pending(), EndTurn())
    assert remaining.attack_replays == 0
    assert REPLAY.key not in remaining.power_stacks


def test_nonreplayable_attack_keeps_replay_charge_but_remains_copyable():
    pending = _pending((NONREPLAYABLE, ATTACK))
    first = step(pending, PlayCard(0))
    assert (first.enemy_hp, first.attack_replays) == (9, 1)
    second = step(first, PlayCard(0))
    assert (second.enemy_hp, second.attack_replays) == (7, 0)
    assert NONREPLAYABLE.copyable
    assert {token.kind for token in mechanic_tokens(NONREPLAYABLE)} >= {294}
    assert not any(token.kind == 32 for token in mechanic_tokens(NONREPLAYABLE))
    assert SemanticEntityEncoder()(NONREPLAYABLE).shape == (64,)


def test_replay_is_encoded_as_timed_resource_and_card_copyability():
    tokens = mechanic_tokens(REPLAY)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_REPLAY
               and t.resource == Resource.ATTACK_REPLAYS for t in tokens)
    assert any(t.trigger == Trigger.END_TURN for t in tokens)
    assert any(t.kind == 32 for t in mechanic_tokens(UNCOPYABLE))
    assert SemanticEntityEncoder()([REPLAY, UNCOPYABLE]).shape == (2, 64)
    with pytest.raises(ValueError, match="positive self-targeted"):
        Effect(EffectType.GRANT_ATTACK_REPLAY, 0, Target.SELF)
