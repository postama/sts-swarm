import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, PowerDefinition, Resource,
                           Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.definitions import EnemyMove


CONFUSION = PowerDefinition("confusion_fixture", (), max_stacks=3,
                            replace_stacks_on_apply=True,
                            next_card_energy_cost_per_stack=1,
                            consume_on_card_play=True)
LATCHED_COST = PowerDefinition("latched_cost_fixture", (), min_stacks=-1,
                               max_stacks=3, replace_stacks_on_apply=True,
                               next_card_energy_cost_per_stack=1,
                               reset_stacks_after_card_play=-1)
ENEMY = EnemyDefinition("confuser", 10, 0, moves=(EnemyMove(
    "confuse", (1, 2, 3, 4, 5, 6), (),
    intent_effects=(Effect(EffectType.APPLY_POWER, 2, Target.PLAYER,
                           power=CONFUSION),),
),))
FREE = CardDefinition("free_fixture", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
CHEAP = CardDefinition("cheap_fixture", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
X_CARD = CardDefinition("x_fixture", -1, (
    Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),
))


def test_signed_energy_override_stays_present_and_replaces_inactive_stacks():
    enemy = EnemyDefinition("latched_confuser", 10, 0, moves=(EnemyMove(
        "confuse", (1, 2, 3, 4, 5, 6), (),
        intent_effects=(Effect(EffectType.APPLY_POWER, 2, Target.PLAYER,
                               power=LATCHED_COST),),
    ),), prebattle_effects=(Effect(EffectType.APPLY_POWER, -1, Target.PLAYER,
                                  power=LATCHED_COST),))
    state = new_game(deck=(), cards={FREE.key: FREE, CHEAP.key: CHEAP},
                     enemy=enemy)
    assert state.power_stacks[LATCHED_COST.key] == 2
    state.hand = [FREE.key, CHEAP.key]
    state = step(state, PlayCard(0))
    assert (state.energy, state.power_stacks[LATCHED_COST.key]) == (1, -1)
    assert LATCHED_COST.key in state.player_power_definitions
    state = step(state, PlayCard(0))
    assert (state.energy, state.power_stacks[LATCHED_COST.key]) == (0, -1)
    state = step(state, EndTurn())
    assert state.power_stacks[LATCHED_COST.key] == 2
    tokens = mechanic_tokens(LATCHED_COST)
    assert any(token.kind == 309 and token.trigger == Trigger.CARD_PLAYED
               and token.amount == -math.log1p(1) for token in tokens)


def test_enemy_confusion_replaces_stacks_and_changes_only_next_card_payment():
    state = new_game(deck=(), cards={FREE.key: FREE, CHEAP.key: CHEAP},
                     enemy=ENEMY)
    assert state.power_stacks[CONFUSION.key] == 2
    state = step(state, EndTurn())
    assert state.power_stacks[CONFUSION.key] == 2
    state.hand = [FREE.key, CHEAP.key]
    state = step(state, PlayCard(0))
    assert (state.energy, state.block) == (1, 1)
    assert CONFUSION.key not in state.power_stacks
    state = step(state, PlayCard(0))
    assert (state.energy, state.block) == (0, 2)


def test_confusion_requires_its_energy_even_for_zero_cost_card():
    state = new_game(deck=(), cards={FREE.key: FREE}, enemy=ENEMY)
    state.hand = [FREE.key]
    state.energy = 1
    assert not any(isinstance(action, PlayCard) for action in legal_actions(state))


def test_confusion_sets_x_card_energy_to_its_threshold():
    state = new_game(deck=(), cards={X_CARD.key: X_CARD}, enemy=ENEMY)
    state.hand = [X_CARD.key]
    plays = [action for action in legal_actions(state)
             if isinstance(action, PlayCard)]
    assert len(plays) == 1 and plays[0].x_energy == 2
    state = step(state, plays[0])
    assert (state.energy, state.block) == (1, 2)


def test_energy_override_is_encoded_as_energy_and_one_card_duration():
    tokens = mechanic_tokens(CONFUSION)
    assert any(token.kind == 112 for token in tokens)
    assert any(token.kind == 113 and token.resource == Resource.ENERGY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 114 and token.trigger == Trigger.CARD_PLAYED
               for token in tokens)
    assert SemanticEntityEncoder()(CONFUSION).shape == (64,)
