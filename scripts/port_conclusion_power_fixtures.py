"""Actual Python Conclusion Power: capped applications, removals and end-turn release."""
import itertools
import json
from pathlib import Path
from unittest.mock import patch

from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, Target, legal_actions, new_game
from spire_rl.game.content.board_game.powers.conclusion import POWER
from spire_rl.game.engine import _resolve, _resolve_end_turn_events


def snapshot(state):
    return {"stacks": state.power_stacks.get(POWER.key, 0), "energy": state.energy,
            "playable": [state.hand[a.hand_index] for a in legal_actions(state) if isinstance(a, PlayCard)]}


def fixtures():
    cases = []
    for initial, addition, removal in itertools.product((0, 1), (0, 1, 3), (False, True)):
        cards = {"free": CardDefinition("free", 0, (), card_kind=CardKind.SKILL, retain=True),
                 "paid": CardDefinition("paid", 1, (), card_kind=CardKind.SKILL, retain=True)}
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
        state.hand = ["free", "paid"]
        state.energy = 3
        for count in (initial, addition):
            _resolve(state, Effect(EffectType.APPLY_POWER, count, Target.SELF, power=POWER))
        applied = snapshot(state)
        if removal:
            _resolve(state, Effect(EffectType.REMOVE_POWER, 0, Target.SELF, power=POWER))
        removed = snapshot(state)
        with patch("spire_rl.game.engine._finish_end_turn_enemy_phase"):
            _resolve_end_turn_events(state, ())
        cases.append({"initial": initial, "addition": addition, "removal": removal,
                      "applied": applied, "removed": removed, "ended": snapshot(state)})
    return {"schema_version": 1, "classification": "python_checkpoint_parity",
            "reference": "powers.conclusion.POWER; actual apply/remove and end-turn cleanup; enemy phase paused",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/conclusion_power.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
