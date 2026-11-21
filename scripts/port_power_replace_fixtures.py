"""Actual Python additive/replacement stack application, including zero no-op and caps."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect, new_game
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for replace, cap, initial, application, seed in itertools.product(
        (False, True), (None, 3), (0, 1, 5), (0, 1, 3, 9), (0, 42)
    ):
        power = PowerDefinition("group", (), (TriggeredEffect(Trigger.END_TURN, 1.0,
            (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),),
            max_stacks=cap, replace_stacks_on_apply=replace)
        state = new_game(deck=(), cards={}, enemy_hp=40, enemy_attack=0)
        state.rng = RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, initial, Target.SELF, power=power))
        before = state.power_stacks.get(power.key, 0)
        _resolve(state, Effect(EffectType.APPLY_POWER, application, Target.SELF, power=power))
        cases.append({"replace": replace, "cap": cap, "initial": initial, "application": application,
                      "seed": seed, "before": before, "after": state.power_stacks.get(power.key, 0),
                      "present": power.key in state.player_power_definitions, "rng_state": state.rng.state})
    return {"schema_version": 1, "reference": "PowerDefinition.replace_stacks_on_apply and actual APPLY_POWER",
            "classification": "python_mechanic_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/power_replace.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
