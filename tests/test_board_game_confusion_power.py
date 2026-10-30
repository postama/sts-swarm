"""Pinned source: powers/BGConfusionPower.java."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import REINFORCED_BODY
from spire_rl.game.content.board_game.powers import POWERS
from spire_rl.game.content.board_game.powers.confusion import POWER
from spire_rl.game.definitions import EnemyMove


FREE = CardDefinition("confusion-power-free", 0, ())
PAID = CardDefinition("confusion-power-paid", 1, ())


def test_confusion_inactive_sentinel_does_not_change_card_cost():
    enemy = EnemyDefinition("confusion-power-prebattle", 10, 0,
                            prebattle_effects=(Effect(
                                EffectType.APPLY_POWER, -1, Target.PLAYER,
                                power=POWER),))
    state = new_game(deck=(), cards={PAID.key: PAID}, enemy=enemy)
    assert state.power_stacks[POWER.key] == -1
    state.hand = [PAID.key]
    played = step(state, PlayCard(0))
    assert (played.energy, played.power_stacks[POWER.key]) == (2, -1)


def test_confusion_replaces_energy_cost_then_resets_without_expiring():
    enemy = EnemyDefinition("confusion-power-reapply", 10, 0, moves=(EnemyMove(
        "confuse", (1, 2, 3, 4, 5, 6), (),
        intent_effects=(Effect(EffectType.APPLY_POWER, 2, Target.PLAYER,
                               power=POWER),),
    ),), prebattle_effects=(Effect(EffectType.APPLY_POWER, -1,
                                  Target.PLAYER, power=POWER),))
    state = new_game(deck=(), cards={FREE.key: FREE, PAID.key: PAID},
                     enemy=enemy)
    assert state.power_stacks[POWER.key] == 2
    state.hand = [FREE.key, PAID.key]
    state.energy = 1
    assert not any(isinstance(action, PlayCard) for action in legal_actions(state))
    state.energy = 3
    after_free = step(state, PlayCard(0))
    assert (after_free.energy, after_free.power_stacks[POWER.key]) == (1, -1)
    after_paid = step(after_free, PlayCard(0))
    assert (after_paid.energy, after_paid.power_stacks[POWER.key]) == (0, -1)


def test_confusion_encodes_signed_inactive_reset_and_energy_requirement():
    assert POWERS[POWER.key] is POWER
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 113 and token.resource == Resource.ENERGY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 309 and token.trigger == Trigger.CARD_PLAYED
               and token.amount == -math.log1p(1) for token in tokens)
    assert any(token.kind == 302 and token.amount == -math.log1p(1)
               for token in tokens)


def test_confusion_sets_both_payment_and_x_value_for_next_x_card():
    state = new_game(deck=(), cards={REINFORCED_BODY.key: REINFORCED_BODY},
                     enemy_attack=0)
    state.hand = [REINFORCED_BODY.key]
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 2
    assert PlayCard(0, x_energy=2) in legal_actions(state)
    played = step(state, PlayCard(0, x_energy=2))
    assert (played.energy, played.block) == (1, 3)
    assert played.power_stacks[POWER.key] == -1


def test_confusion_replaces_higher_printed_cost_for_one_card():
    expensive = CardDefinition("confusion_expensive_fixture", 3, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    state = new_game(deck=(), cards={expensive.key: expensive},
                     enemy_attack=0)
    state.hand = [expensive.key]
    state.energy = 1
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    assert PlayCard(0) in legal_actions(state)
    played = step(state, PlayCard(0))
    assert (played.energy, played.block) == (0, 1)
    assert played.power_stacks[POWER.key] == -1
