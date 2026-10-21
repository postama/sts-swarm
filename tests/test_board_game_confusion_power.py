from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, legal_actions, new_game,
                           step)
from spire_rl.game.content.board_game.cards import REINFORCED_BODY
from spire_rl.game.content.board_game.powers import POWERS
from spire_rl.game.content.board_game.powers.confusion import POWER


def test_confusion_power_changes_next_card_cost_then_clears():
    card = CardDefinition("cost_zero_fixture", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    enemy = EnemyDefinition("confusion_source", 10, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 3, Target.PLAYER, power=POWER),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy=enemy)
    state.hand = [card.key]
    state = step(state, PlayCard(0))
    assert (state.energy, state.block) == (0, 1)
    assert POWER.key not in state.power_stacks


def test_confusion_sets_both_payment_and_x_value_for_next_x_card():
    state = new_game(deck=(), cards={REINFORCED_BODY.key: REINFORCED_BODY},
                     enemy_attack=0)
    state.hand = [REINFORCED_BODY.key]
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 2
    assert PlayCard(0, x_energy=2) in legal_actions(state)
    played = step(state, PlayCard(0, x_energy=2))
    assert (played.energy, played.block) == (1, 3)
    assert POWER.key not in played.power_stacks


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
    assert POWER.key not in played.power_stacks


def test_confusion_power_is_registered_with_energy_override_tokens():
    assert POWERS[POWER.key] is POWER
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 113 and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.kind == 114 for token in tokens)
