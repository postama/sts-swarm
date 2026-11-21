"""Actual single-target Noxious Fumes callbacks and every legal enemy choice."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, Trigger, legal_actions, new_game, step
from spire_rl.game.actions import ChooseEnemyTarget
from spire_rl.game.content.board_game.powers.noxious_fumes import POWER
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy, _trigger
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
            "poison": state.enemy_poison if active else member.poison})
    return {"enemies": enemies, "stacks": state.power_stacks[POWER.key], "rng_state": state.rng.state}


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2))
    for stacks, target, other, seed in itertools.product((1, 3), (0, 10, 29), (0, 1), (0, 42)):
        state = new_game(deck=(), cards={}, enemies=enemies)
        state.rng = RNG(seed)
        for i, amount in enumerate((target, other)):
            with _target_enemy(state, i):
                _resolve(state, Effect(EffectType.APPLY_POISON, amount, Target.ENEMY))
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        _trigger(state, Trigger.TURN_START_AFTER_DRAW)
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]
        cases.append({"stacks": stacks, "target": target, "other": other, "seed": seed,
            "targets": [a.enemy_index for a in actions],
            "choices": [{"target": a.enemy_index, "after": snapshot(step(state, a))} for a in actions]})
    return {"schema_version": 1, "reference": "actual Noxious Fumes POWER; TURN_START_AFTER_DRAW and ChooseEnemyTarget",
        "classification": "python_callback_target_and_resource_parity_not_full_turn_timing_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/noxious_fumes.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
