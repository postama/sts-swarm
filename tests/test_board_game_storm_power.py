from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Trigger, new_game, step
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.powers import POWERS, STORM


def test_storm_power_channels_one_lightning_per_stack_after_draw():
    state = new_game(deck=(), hand_size=1, enemy_attack=0)
    state.orb_slots = 3
    state.player_power_definitions[STORM.key] = STORM
    state.power_stacks[STORM.key] = 2
    result = step(state, EndTurn())
    assert result.orbs == [LIGHTNING, LIGHTNING]
    assert state.orbs == []


def test_storm_power_encoder_marks_timing_stacks_and_orb():
    assert POWERS[STORM.key] is STORM
    tokens = mechanic_tokens(STORM)
    assert any(t.trigger == Trigger.TURN_START_AFTER_DRAW for t in tokens)
    assert any(t.kind == 25 for t in tokens)
    assert any(t.effect_type == EffectType.CHANNEL_ORB for t in tokens)
    assert any(t.entity_type == 5 for t in tokens)
