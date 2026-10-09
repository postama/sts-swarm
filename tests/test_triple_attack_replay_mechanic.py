import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PotionDefinition, PowerDefinition, Resource, Target,
                           Trigger, TriggeredEffect, UsePotion, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SHIV_SURROGATE
from spire_rl.game.content.board_game.powers import DOUBLE_ATTACK


TRIPLE = PowerDefinition("test-triple-attack", (
    Effect(EffectType.GRANT_ATTACK_TRIPLE, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.CLEAR_ATTACK_TRIPLE, 0, Target.SELF),
    )),
))
GRANT_BOTH = PotionDefinition("test-grant-both", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIPLE),
))


def test_triple_attack_takes_priority_and_resolves_three_separate_hits():
    state = new_game(deck=(), cards=CARDS, potions=(GRANT_BOTH,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = ["BGStrike_R", "BGStrike_R"]
    state.enemy_block = 2
    pending = step(state, UsePotion(0))
    tripled = step(pending, PlayCard(0))
    assert (tripled.enemy_block, tripled.enemy_hp) == (0, 9)
    assert (tripled.triple_attack_replays, tripled.attack_replays) == (0, 1)
    assert (tripled.attacks_played_this_turn, tripled.energy) == (3, pending.energy - 1)
    doubled = step(tripled, PlayCard(0))
    assert (doubled.enemy_hp, doubled.attack_replays) == (7, 0)
    assert doubled.attacks_played_this_turn == 5


def test_triple_attack_skips_uncopyable_attack_and_expires():
    grant = PotionDefinition("grant-triple", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIPLE),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), enemy_attack=0)
    state.hand = [SHIV_SURROGATE.key]
    pending = step(state, UsePotion(0))
    played = step(pending, PlayCard(0))
    assert played.triple_attack_replays == 1
    assert played.enemy_hp == state.enemy_hp - 1
    expired = step(played, EndTurn())
    assert expired.triple_attack_replays == 0
    assert TRIPLE.key not in expired.power_stacks


def test_triple_attack_resource_and_count_are_encoded_distinctly():
    tokens = mechanic_tokens(TRIPLE)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_TRIPLE
               and t.resource == Resource.ATTACK_REPLAYS for t in tokens)
    assert any(t.trigger == Trigger.END_TURN for t in tokens)
    assert SemanticEntityEncoder()([TRIPLE, DOUBLE_ATTACK]).shape == (2, 64)
    with pytest.raises(ValueError, match="positive self-targeted"):
        Effect(EffectType.GRANT_ATTACK_TRIPLE, 0, Target.SELF)
