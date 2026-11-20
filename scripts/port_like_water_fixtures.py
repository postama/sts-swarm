"""Actual Like Water end-turn callbacks with explicit resource-cap corrections."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, Stance, Target, Trigger, new_game
from spire_rl.game.content.board_game.powers.like_water import POWER
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for stacks, stance, block, seed in product((1, 2, 3, 998, 999, 1000), Stance, (0, 19, 20), (0, 42)):
        state = new_game(deck=(), cards={}, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.stance, state.block, state.rng = stance, block, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        _trigger(state, Trigger.END_TURN_BEFORE_CARDS)
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "block": block, "seed": seed,
                      "after_stacks": state.power_stacks[POWER.key], "python_block": state.block,
                      "after_block": min(20, state.block), "rng_state": state.rng.state,
                      "classification": "official_block_cap_correction" if state.block > 20 else "python_callback_parity"})
    return {"schema_version": 1, "reference": "powers.like_water; APPLY_POWER and END_TURN_BEFORE_CARDS callback",
            "comparison_scope": "callback resources after draining deferred abilities, not full combat timing", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/like_water.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
