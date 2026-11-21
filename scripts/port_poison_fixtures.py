"""Actual shared Poison applications and two board-game end-turn callbacks."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, Trigger, new_game
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy, _trigger
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
            "block": state.enemy_block if active else member.block,
            "poison": state.enemy_poison if active else member.poison})
    return {"enemies": enemies, "rng_state": state.rng.state}


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(3))
    for a, b, c, seed in itertools.product((0, 1, 20, 30), (0, 5, 20), (0, 5, 30), (0, 42)):
        state = new_game(deck=(), cards={}, enemies=enemies)
        state.rng = RNG(seed)
        for member in state.enemy_members:
            member.block = 7
        state.enemy_block = 7
        checkpoints = []
        for i, amount in enumerate((a, b, c)):
            with _target_enemy(state, i):
                _resolve(state, Effect(EffectType.APPLY_POISON, amount, Target.ENEMY))
            checkpoints.append(snapshot(state))
        for _ in range(2):
            _trigger(state, Trigger.END_TURN_BEFORE_CARDS)
            checkpoints.append(snapshot(state))
        cases.append({"amounts": [a, b, c], "seed": seed, "checkpoints": checkpoints})
    return {"schema_version": 1, "reference": "APPLY_POISON and actual Poison proccer END_TURN_BEFORE_CARDS callback",
        "classification": "python_poison_pool_and_hp_callback_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/poison.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
