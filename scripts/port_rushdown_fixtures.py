"""Actual Python Rushdown callbacks over repeated and ignored stance entries."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, Stance, Target, new_game
from spire_rl.game.content.board_game.powers.rushdown import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for stacks, initial, blocked, seed in product((1, 2, 3), Stance, (False, True), (0, 42)):
        cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c", "d", "e")}
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.draw_pile, state.stance = [], list(cards), initial
        state.no_draw, state.rng = blocked, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        checkpoints = []
        for destination in (Stance.WRATH, Stance.CALM, Stance.WRATH, Stance.WRATH, Stance.NEUTRAL, Stance.WRATH):
            _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=destination))
            checkpoints.append({"requested": destination.name.lower(), "stance": state.stance.name.lower(),
                                "energy": state.energy, "hand": state.hand.copy(), "draw": state.draw_pile.copy(),
                                "rng_state": state.rng.state})
        cases.append({"stacks": stacks, "initial": initial.name.lower(), "blocked": blocked,
                      "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "powers.rushdown; _resolve APPLY_POWER/CHANGE_STANCE callbacks",
            "classification": "python_callback_result_parity",
            "comparison_scope": "state after draining deferred Elixir abilities; not identical callback timing", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/rushdown.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
