"""Pinned source: BGChampPhase2WarningPower.java has no active hook."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Resource, Trigger
from spire_rl.game.content.board_game.powers import CHAMP_PHASE2_WARNING, POWERS


def test_champ_warning_is_registered_as_phase_marker():
    assert POWERS[CHAMP_PHASE2_WARNING.key] is CHAMP_PHASE2_WARNING
    assert CHAMP_PHASE2_WARNING.max_stacks == 1
    assert CHAMP_PHASE2_WARNING.marks_first_defeat_revival
    assert not CHAMP_PHASE2_WARNING.triggered_effects
    assert any(token.kind == 176 and token.trigger == Trigger.ENEMY_DEFEATED
               and token.resource == Resource.ENEMY_PHASE
               for token in mechanic_tokens(CHAMP_PHASE2_WARNING))
