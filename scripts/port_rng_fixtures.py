"""Generate exact replay expectations from the Python RNG reference."""
import json
from pathlib import Path

from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for seed in (0, 1, 42, -1, (1 << 64) - 1, 1 << 70):
        rng = RNG(seed)
        draws = []
        for _ in range(32):
            value = rng.random()
            draws.append({"numerator": int(value * (1 << 53)), "state": rng.state})
        shuffles = []
        for size in (0, 1, 2, 5, 30):
            rng = RNG(seed)
            items = list(range(size))
            rng.shuffle(items)
            shuffles.append({"size": size, "items": items, "state": rng.state})
        cases.append({"seed": seed, "draws": draws, "shuffles": shuffles})
    return {"schema_version": 1, "reference": "spire_rl/game/rng.py", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/rng.json"
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
