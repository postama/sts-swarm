"""Compare ordinary bounded status arithmetic with Python's shared resolver."""
import json
from pathlib import Path

from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.engine import _resolve


def fixtures():
    cases = []
    for role in ("player", "enemy"):
        for op, resource, cap in (("gain_strength", "strength", 8),
                                  ("apply_weak", "weak", 3), ("apply_vulnerable", "vulnerable", 3)):
            for initial in (0, cap - 1, cap):
                for amount in (0, 1, 5, 15):
                    state = new_game(enemy_hp=20, enemy_attack=0)
                    attribute = f"{role}_{resource}"
                    setattr(state, attribute, initial)
                    target = Target.ENEMY if role == "enemy" else Target.SELF if resource == "strength" else Target.PLAYER
                    effect_type = EffectType.GAIN_STRENGTH if resource == "strength" else getattr(EffectType, op.upper())
                    _resolve(state, Effect(effect_type, amount, target))
                    cases.append({"role": role, "op": op, "resource": resource, "initial": initial,
                                  "amount": amount, "after": getattr(state, attribute)})
    return {"schema_version": 1, "reference": "engine._resolve ordinary statuses", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/status.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
