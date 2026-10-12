from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, new_game, step)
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


def test_confusion_power_is_registered_with_energy_override_tokens():
    assert POWERS[POWER.key] is POWER
    tokens = mechanic_tokens(POWER)
    assert any(token.kind == 113 and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.kind == 114 for token in tokens)
