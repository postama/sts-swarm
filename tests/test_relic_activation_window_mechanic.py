"""A die-gated relic may have a one-card opportunity window."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, RelicDefinition, Target, Trigger,
                           TriggeredEffect, UseRelic, legal_actions, new_game,
                           step)
from spire_rl.game.engine import _trigger


WINDOW = PowerDefinition("test_relic_window", (), max_stacks=1,
                         expires_after_end_turn=True,
                         expires_on_manual_card_play=True)
RELIC = RelicDefinition("test_window_relic", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=WINDOW),
    ), requires_die_rolls=(1, 2)),
), active_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    active_uses_per_turn=1, active_window_power=WINDOW)
CARD = CardDefinition("window_test_card", 0, ())


def _rolled_state(roll: int):
    state = new_game(deck=(), cards={CARD.key: CARD}, relics=(RELIC,))
    state.power_stacks.clear()
    state.player_power_definitions.clear()
    state.enemy_roll = roll
    state.die_roll_locked = True
    state.hand = [CARD.key]
    _trigger(state, Trigger.DIE_LOCK)
    return state


def test_relic_window_opens_on_matching_roll_and_closes_on_use_or_card_play():
    state = _rolled_state(1)
    assert state.power_stacks[WINDOW.key] == 1
    assert UseRelic(0) in legal_actions(state)
    used = step(state, UseRelic(0))
    assert used.block == 1
    assert WINDOW.key not in used.power_stacks
    assert UseRelic(0) not in legal_actions(used)
    played = step(state, PlayCard(0))
    assert WINDOW.key not in played.power_stacks
    assert UseRelic(0) not in legal_actions(played)


def test_relic_window_roll_gate_and_encoder():
    assert UseRelic(0) not in legal_actions(_rolled_state(3))
    tokens = mechanic_tokens(RELIC)
    assert any(token.kind == 186 for token in tokens)
    assert sum(token.kind == 187 for token in tokens) == 2
    assert any(token.kind == 185 for token in tokens)
    with pytest.raises(ValueError, match="unique rolls"):
        TriggeredEffect(Trigger.DIE_LOCK, 1.0, (),
                        requires_die_rolls=(1, 1))
