import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Resource, Target, Trigger,
                           TriggeredEffect, new_game, step)


TIMED = PowerDefinition("timed_source_power", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),
), exhaust_source_on_expiry=True, remove_power_play_count_on_expiry=True)
SHORT = CardDefinition("short_timed", 0, (
    Effect(EffectType.APPLY_TIMED_POWER, 1, Target.SELF, power=TIMED),), power=True)
LONG = CardDefinition("long_timed", 0, (
    Effect(EffectType.APPLY_TIMED_POWER, 3, Target.SELF, power=TIMED),), power=True)
SKIP_FINAL = PowerDefinition("skip_final_timed", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),
), exhaust_source_on_expiry=True, skip_final_timed_trigger=True)
SKIP_CARD = CardDefinition("skip_final_card", 0, (
    Effect(EffectType.APPLY_TIMED_POWER, 2, Target.SELF, power=SKIP_FINAL),),
    power=True)


def test_timed_power_instances_resolve_and_expire_independently():
    state = new_game(deck=(), cards={SHORT.key: SHORT, LONG.key: LONG},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [SHORT.key, LONG.key]
    first = step(state, PlayCard(0))
    both = step(first, PlayCard(0))
    assert both.powers_played_this_combat == 2
    assert len(both.timed_power_instances) == 2
    assert len(both.clone().timed_power_instances) == 2
    turn_two = step(both, EndTurn())
    assert turn_two.block == 2
    assert turn_two.exhaust_pile == [SHORT.key]
    assert turn_two.active_powers == [LONG.key]
    assert turn_two.powers_played_this_combat == 1
    turn_three = step(turn_two, EndTurn())
    assert turn_three.block == 1
    assert turn_three.exhaust_pile == [SHORT.key]
    turn_four = step(turn_three, EndTurn())
    assert turn_four.block == 1
    assert turn_four.exhaust_pile == [SHORT.key, LONG.key]
    assert turn_four.active_powers == []
    assert turn_four.powers_played_this_combat == 0


def test_timed_power_encoder_exposes_duration_turns_and_expiry():
    tokens = mechanic_tokens(LONG)
    assert any(token.effect_type == EffectType.APPLY_TIMED_POWER
               and token.resource == Resource.TURN_NUMBER
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.kind == 96 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
    assert any(token.kind == 97 and token.resource == Resource.POWERS_PLAYED_THIS_COMBAT
               for token in tokens)


def test_timed_power_can_expire_without_firing_on_final_tick():
    state = new_game(deck=(), cards={SKIP_CARD.key: SKIP_CARD},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [SKIP_CARD.key]
    played = step(state, PlayCard(0))
    next_turn = step(played, EndTurn())
    assert next_turn.block == 1
    assert next_turn.timed_power_instances[0][1] == 1
    final = step(next_turn, EndTurn())
    assert final.block == 0
    assert final.exhaust_pile == [SKIP_CARD.key]
    assert final.timed_power_instances == []
    assert any(token.kind == 105 and token.resource == Resource.TURN_NUMBER
               for token in mechanic_tokens(SKIP_CARD))
