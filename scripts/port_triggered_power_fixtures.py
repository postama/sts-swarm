"""Parameterized actual Power callback fixtures, separate from full-turn timing."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, Stance, Target, Trigger, new_game
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG


def fixtures(name):
    module = importlib.import_module(f"spire_rl.game.content.board_game.powers.{name}")
    if name != "study":
        raise ValueError(f"Add the shared callback scenario for {name}")
    cases = []
    for stacks, stance, blocked, draw_count, seed in itertools.product((1, 2, 4), Stance, (False, True), (0, 1, 4), (0, 42)):
        keys = [f"draw-{i}" for i in range(draw_count)]
        cards = {k: CardDefinition(k, 0, ()) for k in keys}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.stance, state.no_draw = [], list(keys), stance, blocked
        state.rng = RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=module.POWER))
        _trigger(state, Trigger.TURN_START_AFTER_DRAW)
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "blocked": blocked, "draw": keys,
                      "seed": seed, "after": {"hand": state.hand, "draw": state.draw_pile,
                      "stacks": state.power_stacks[module.POWER.key], "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": f"actual powers.{name}; _resolve/APPLY_POWER and _trigger/TURN_START_AFTER_DRAW", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("power")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.power), separators=(",", ":")) + "\n")
