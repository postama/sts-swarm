"""Stack-scaled triggered Power resource comparisons."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.definitions import PowerDefinition, Trigger, TriggeredEffect
from spire_rl.game.engine import _exhaust_card, _resolve


def fixtures():
    cases = []
    power = PowerDefinition("group", (), (TriggeredEffect(Trigger.CARD_EXHAUST, 1.0,
        (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),), scale_with_power_stacks=True),))
    for stacks in (1, 2, 4):
        for events in (1, 2):
            for block in (0, 17):
                card = CardDefinition("idle", 0, ())
                state = new_game(deck=(), cards={"idle": card}, enemy_hp=20, enemy_attack=0)
                state.block = block
                _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
                for _ in range(events):
                    _exhaust_card(state, "idle")
                cases.append({"stacks": stacks, "events": events, "initial_block": block,
                              "python_block": state.block, "expected_block": min(20, state.block),
                              "classification": "official_block_cap_correction" if state.block > 20 else "python_parity"})
    return {"schema_version": 1, "reference": "engine._resolve/APPLY_POWER and _exhaust_card",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/powers.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
