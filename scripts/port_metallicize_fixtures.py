"""Actual Python Metallicize protection across repeated full turn transitions."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.engine import _resolve


def fixtures():
    cases = []
    for stacks, block in product((1, 2, 3), (0, 2, 19)):
        state = new_game(deck=(), cards={}, player_hp=20, enemy_hp=100, enemy_attack=3)
        state.hand, state.draw_pile, state.discard_pile, state.block = [], [], [], block
        _resolve(state, Effect(EffectType.GAIN_METALLICIZE, stacks, Target.SELF))
        checkpoints = []
        for _ in range(2):
            state = step(state, EndTurn())
            checkpoints.append({"hp": state.player_hp, "block": state.block, "energy": state.energy,
                                "stacks": state.player_metallicize})
        cases.append({"stacks": stacks, "block": block, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "GAIN_METALLICIZE; step/EndTurn with a fixed 3-damage enemy",
            "classification": "python_resource_parity",
            "comparison_scope": "HP, Block reset, Energy and persistence; not RNG or complete combat parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/metallicize.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
