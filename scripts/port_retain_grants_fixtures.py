"""Python cleanup checkpoints for temporary per-copy Retain (enemy phase paused)."""
import itertools
import json
from pathlib import Path
from unittest.mock import patch

from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.engine import _finish_end_turn_hand_effects, _resolve_end_turn_events


def cleanup(state):
    _resolve_end_turn_events(state, ())
    if state.pending_end_turn_hand_order:
        state.pending_end_turn_hand_order = False
        indices = tuple(i for i, key in enumerate(state.hand) if state.cards[key].end_turn_effects)
        _finish_end_turn_hand_effects(state, indices, False)


def snapshot(state):
    return {
        "hand": list(state.hand), "discard": list(state.discard_pile),
        "exhaust": list(state.exhaust_pile), "hp": state.player_hp,
        "retained": sorted(state.hand[i] for i in state.retained_hand_indices),
        "retain_grants": sorted(state.hand[i] for i in state.forced_retain_hand_indices),
    }


def fixtures():
    cases = []
    for ethereal, inherent, prior, mask in itertools.product((False, True), (False, True),
                                                          (False, True), range(4)):
        shared = CardDefinition("shared", 0, (), ethereal=ethereal, retain=inherent,
                                end_turn_effects=(Effect(EffectType.LOSE_HP, 1, Target.SELF),))
        cards = {"a": shared, "b": shared,
                 "normal": CardDefinition("normal", 0, ()),
                 "permanent": CardDefinition("permanent", 0, (), retain=True)}
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0, player_hp=10)
        state.hand = ["a", "b", "normal", "permanent"]
        state.forced_retain_hand_indices = {i for i in range(2) if mask & (1 << i)}
        state.retained_hand_indices = {0, 1} if prior else set()
        initial = snapshot(state)
        with patch("spire_rl.game.engine._finish_end_turn_enemy_phase"):
            if ethereal:
                state.forced_retain_hand_indices.clear()
            cleanup(state)
            first = snapshot(state)
            cleanup(state)
            second = snapshot(state)
        cases.append({"ethereal": ethereal, "inherent": inherent, "prior": prior,
                      "initial": initial, "first": first, "second": second})
    return {"schema_version": 1, "classification": "python_checkpoint_with_ethereal_correction",
            "reference": "engine._resolve_end_turn_events; enemy phase paused at each cleanup",
            "scope": "32 cases, two physical copies sharing a definition, two cleanup boundaries; "
                     "Ethereal is applied despite temporary Retain per rulebook p.24",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/retain_grants.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
