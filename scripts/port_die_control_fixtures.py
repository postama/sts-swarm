"""Tentative die-window evidence using existing Python modifier relics/potion."""
import argparse
import json
from pathlib import Path

from spire_rl.game import (Effect, EffectType, EnemyDefinition, LockDieRoll, SelectDieRoll,
                           Target, UseRelic, legal_actions, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.rng import RNG
from spire_rl.game.content.board_game.relics.the_abacus import RELIC as UP
from spire_rl.game.content.board_game.relics.toolbox import RELIC as DOWN
from spire_rl.game.content.board_game.relics.gambling_chip import RELIC as REROLL
from spire_rl.game.content.board_game.potions.gamblers_brew import POTION as SELECT


def snapshot(state, names):
    available = []
    for action in legal_actions(state):
        if isinstance(action, UseRelic):
            available.append(names[action.relic_index])
        elif isinstance(action, SelectDieRoll):
            available.append(f"select/{action.roll}")
        elif isinstance(action, LockDieRoll):
            available.append("lock")
    uses = {name: state.relic_uses[index] for index, name in enumerate(names)}
    return {"face": state.enemy_roll, "initial": state.initial_die_roll,
            "locked": state.die_roll_locked, "index": state.enemy_move_index,
            "enemy_block": state.enemy_block, "rng_state": state.rng.state,
            "uses": uses, "select_consumed": not state.potions,
            "available": sorted(available)}


def fixtures():
    cases = []
    configs = [(["up", "down", "reroll"], ["up", "up", "down", "up", "reroll", "down", "lock"]),
               (["up"], ["up", "up", "up", "lock"]),
               (["down"], ["down", "lock"]),
               (["reroll"], ["reroll", "lock"]),
               (["select"], [6, 1, "initial", 2, "lock"]),
               (["up", "down"], ["up", "down", "down", "lock"])]
    enemy = EnemyDefinition("control-fixture", 10, 0, moves=(
        EnemyMove("low", (1, 2, 3), (), intent_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),)),
        EnemyMove("high", (4, 5, 6), (), intent_effects=(Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),))))
    sources = {"up": UP, "down": DOWN, "reroll": REROLL}
    for seed in range(12):
        for controls, sequence in configs:
            names = [name for name in controls if name != "select"]
            state = new_game(deck=(), enemy=enemy, seed=seed,
                             relics=tuple(sources[name] for name in names), potions=(SELECT,) if "select" in controls else ())
            initial = snapshot(state, names)
            steps = []
            for choice in sequence:
                if choice == "initial":
                    choice = state.initial_die_roll
                action = LockDieRoll() if choice == "lock" else SelectDieRoll(choice) if isinstance(choice, int) else UseRelic(names.index(choice))
                state = step(state, action)
                steps.append({"choice": choice, "after": snapshot(state, names)})
            cases.append({"seed": seed, "controls": controls, "initial": initial, "steps": steps})
    # Couple observable outcomes even when the two worker streams start
    # from different RNG states. Keep both private states in the fixture.
    coupled = []
    for index, case in enumerate(cases):
        if case["controls"] != ["reroll"]:
            continue
        faces = (case["initial"]["face"], case["steps"][0]["after"]["face"])
        for alternative in range(100, 2000):
            rng = RNG(alternative)
            first = int(rng.random() * 6) + 1
            after_first = rng.state
            second = int(rng.random() * 6) + 1
            if (first, second) == faces:
                coupled.append({
                    "python_case": index, "native_seed": alternative, "faces": faces,
                    "native_rng_after_initial": after_first, "native_rng_after_reroll": rng.state,
                })
                break
        else:
            raise ValueError(f"No matching RNG outcome stream for {faces}")
    return {"schema_version": 1, "classification": "python_parity",
            "scope": "Non-ambiguous tentative adjustments, rerolls and selector-only potion trials", "cases": cases, "coupled_rerolls": coupled}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/die_controls.json"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the checked-in replay")
    rendered = json.dumps(fixtures(), indent=2) + "\n"
    if parser.parse_args().check:
        if destination.read_text() != rendered:
            raise SystemExit("die control replay fixture is out of date")
    else:
        destination.write_text(rendered)
