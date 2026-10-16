"""Pinned source: BGModeShiftPower.java is Guardian's Block-break marker."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Resource, Trigger
from spire_rl.game.content.board_game.powers import MODE_SHIFT, POWERS


def test_guardian_mode_shift_marker_is_registered_and_encoded():
    assert POWERS[MODE_SHIFT.key] is MODE_SHIFT
    assert MODE_SHIFT.key == "BGMode Shift"
    assert MODE_SHIFT.max_stacks == 1
    assert MODE_SHIFT.marks_block_break_mode_shift
    assert not MODE_SHIFT.triggered_effects
    assert any(token.kind == 178 and token.trigger == Trigger.ENEMY_BLOCK_BROKEN
               and token.resource == Resource.ENEMY_BLOCK
               for token in mechanic_tokens(MODE_SHIFT))
