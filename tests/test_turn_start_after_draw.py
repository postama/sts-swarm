from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                       PowerDefinition, Target, Trigger,
                                       TriggeredEffect)
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


DRAWN = CardDefinition("drawn", 0, (), on_draw_effects=(
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST),
))
POWER = PowerDefinition("after-draw-lightning", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING),
    )),
))


def test_after_draw_trigger_runs_after_drawn_card_effects():
    state = new_game(deck=(DRAWN.key,), cards={DRAWN.key: DRAWN},
                     hand_size=1, enemy_attack=0)
    state.hand = []
    state.draw_pile = [DRAWN.key]
    state.discard_pile = []
    state.orb_slots = 1
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    result = step(state, EndTurn())
    assert result.hand == [DRAWN.key]
    assert result.orbs == [LIGHTNING]
    assert result.block == 2  # Frost resolved its passive, then Lightning evoked it.
