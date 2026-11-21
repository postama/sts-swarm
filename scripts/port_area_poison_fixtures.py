"""Non-scarce generic Python area Poison; scarce allocation is an Elixir convention."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy
from spire_rl.game.rng import RNG
from scripts.port_poison_fixtures import snapshot


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
    for scope, amount, existing, seed, dead in itertools.product(
        ("enemy_row", "all_enemies"), (0, 1, 3), (0, 10), (0, 42), (None, 1)
    ):
        state = new_game(deck=(), cards={}, enemies=enemies,
                         enemy_rows=(0, 0, 1, 2), boss_enemy_index=3)
        if dead is not None:
            state.enemy_members[dead].hp = 0
        state.rng = RNG(seed)
        with _target_enemy(state, 2):
            _resolve(state, Effect(EffectType.APPLY_POISON, existing, Target.ENEMY))
        target = Target.ENEMY_ROW if scope == "enemy_row" else Target.ALL_ENEMIES
        _resolve(state, Effect(EffectType.APPLY_POISON, amount, target))
        cases.append({"scope": scope, "amount": amount, "existing": existing,
                      "seed": seed, "dead": dead, "after": snapshot(state)})
    return {"schema_version": 1, "reference": "actual _resolve area Poison without scarcity",
            "classification": "python_area_resource_parity_not_scarce_allocation_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/area_poison.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
