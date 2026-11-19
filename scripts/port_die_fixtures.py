"""Shared six-face roll sequence from the actual Python enemy-selection helper."""
import json
from pathlib import Path

from spire_rl.game import Effect, EffectType, EnemyDefinition, Target, new_game
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _choose_enemy_move
from spire_rl.game.rng import RNG


def fixtures():
    enemy = EnemyDefinition("die-fixture", 10, 0, moves=(EnemyMove(
        "all-faces", (1, 2, 3, 4, 5, 6), (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),))
    cases = []
    for seed in (0, 1, 42, -1):
        state = new_game(deck=(), enemy=enemy)
        state.rng = RNG(seed)
        rolls = []
        for _ in range(24):
            _choose_enemy_move(state)
            rolls.append({"face": state.enemy_roll, "rng_state": state.rng.state})
        cases.append({"seed": seed, "rolls": rolls})
    return {"schema_version": 1, "reference": "engine._choose_enemy_move shared six-sided roll", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/die.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
