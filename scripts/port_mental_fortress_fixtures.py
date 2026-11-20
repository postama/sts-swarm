"""Python Mental Fortress callback results, keeping raw Block before official cap corrections."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, Stance, Target, new_game
from spire_rl.game.content.board_game.cards.mental_fortress import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for stacks, initial, block, seed in product((1, 2, 3), Stance, (0, 19, 20), (0, 42)):
        state = new_game(deck=(), cards={}, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.stance, state.block, state.rng = initial, block, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        checkpoints = []
        for destination in (Stance.NEUTRAL, Stance.CALM, Stance.WRATH, Stance.WRATH, Stance.NEUTRAL, Stance.CALM):
            _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=destination))
            checkpoints.append({"requested": destination.name.lower(), "stance": state.stance.name.lower(),
                                "energy": state.energy, "python_block": state.block,
                                "block": min(20, state.block), "rng_state": state.rng.state,
                                "classification": "official_block_cap_correction" if state.block > 20 else "python_callback_parity"})
        cases.append({"stacks": stacks, "initial": initial.name.lower(), "block": block,
                      "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "cards.mental_fortress.POWER; _resolve APPLY_POWER/CHANGE_STANCE callbacks",
            "comparison_scope": "resources after draining deferred abilities, not identical Python callback timing", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/mental_fortress.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
