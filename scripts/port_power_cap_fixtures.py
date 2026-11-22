"""Actual Python max_stacks behavior for additive Power applications."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect, new_game
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures(power_definitions=None):
    cases = []
    if power_definitions is None:
        power_definitions = tuple(PowerDefinition("capped", (), (TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0,
            (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),), max_stacks=cap) for cap in (3, 999))
    for power in power_definitions:
        cap = power.max_stacks
        for initial, addition, seed in product((0, 1, cap - 1, cap), (0, 1, 5, 1000), (0, 42)):
            state = new_game(deck=(), cards={}, enemy_hp=40, enemy_attack=0)
            state.rng = RNG(seed)
            _resolve(state, Effect(EffectType.APPLY_POWER, initial, Target.SELF, power=power))
            before = state.power_stacks.get(power.key, 0)
            _resolve(state, Effect(EffectType.APPLY_POWER, addition, Target.SELF, power=power))
            cases.append({"power_key": power.key, "card_block_bonus": state.player_dexterity, "cap": cap, "initial": initial, "addition": addition, "seed": seed,
                          "before": before, "after": state.power_stacks.get(power.key, 0),
                          "rng_state": state.rng.state})
    return {"schema_version": 1, "reference": "PowerDefinition.max_stacks and engine._resolve APPLY_POWER",
            "classification": "python_power_stack_cap_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/power_caps.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
