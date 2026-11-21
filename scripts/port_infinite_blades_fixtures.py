"""Actual Infinite Blades turn-start callback and normalized overflow resolution."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, Trigger, new_game, step
from spire_rl.game.actions import DiscardExcessShiv, UseShiv
from spire_rl.game.content.board_game.powers.infinite_blades import POWER
from spire_rl.game.content.board_game.powers.accuracy import POWER as ACCURACY
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"stored": min(5, state.shivs), "excess": max(0, state.shivs - 5),
        "hp": state.enemy_hp, "block": state.enemy_block, "weak": state.player_weak,
        "vulnerable": state.enemy_vulnerable, "energy": state.energy,
        "cards": state.cards_played_this_turn, "attacks": state.attacks_played_this_turn,
        "rng_state": state.rng.state}


def fixtures():
    cases = []
    for stacks, initial, accuracy, policy, seed in itertools.product((1, 2, 4), (0, 4, 5), (0, 2), ("use", "skip"), (0, 42)):
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
        state.shivs, state.rng, state.energy = initial, RNG(seed), 0
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = 2, 1, 1, 3
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        _resolve(state, Effect(EffectType.APPLY_POWER, accuracy, Target.SELF, power=ACCURACY))
        _trigger(state, Trigger.TURN_START)
        after_trigger = snapshot(state)
        decisions = []
        while state.shivs > 5:
            state = step(state, UseShiv(0) if policy == "use" else DiscardExcessShiv())
            decisions.append(policy)
        cases.append({"stacks": stacks, "initial": initial, "accuracy": accuracy, "seed": seed,
            "after_trigger": after_trigger, "decisions": decisions, "settled": snapshot(state)})
    return {"schema_version": 1, "reference": "actual Infinite Blades POWER, _trigger TURN_START and Shiv actions",
        "classification": "normalized_python_callback_parity_not_full_turn_timing_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/infinite_blades.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
