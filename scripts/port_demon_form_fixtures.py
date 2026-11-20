"""Actual Python Demon Form resource accumulation across three EndTurn actions."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.engine import _resolve


def fixtures():
    cases = []
    for stacks, strength in product((1, 2, 3), (0, 6, 7, 8)):
        state = new_game(deck=(), cards={}, player_hp=20, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = [], [], []
        state.player_strength = strength
        _resolve(state, Effect(EffectType.GAIN_DEMON_FORM, stacks, Target.SELF))
        checkpoints = []
        for _ in range(3):
            state = step(state, EndTurn())
            checkpoints.append({"strength": state.player_strength, "energy": state.energy,
                                "stacks": state.player_demon_form})
        cases.append({"stacks": stacks, "strength": strength, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "GAIN_DEMON_FORM; step/EndTurn",
            "classification": "python_resource_parity",
            "comparison_scope": "Strength, Energy and persistence only; official draw/ability timing differs", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/demon_form.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
