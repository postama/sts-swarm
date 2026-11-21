"""Actual upgraded Noxious Fumes callbacks and every row, without scarcity."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, Trigger, legal_actions, new_game, step
from spire_rl.game.actions import ChooseEnemyTarget
from spire_rl.game.content.board_game.powers.noxious_fumes_aoe import POWER
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy, _trigger
from spire_rl.game.rng import RNG
from scripts.port_poison_fixtures import snapshot


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
    for stacks, existing, seed, dead in itertools.product((1, 3), (0, 10), (0, 42), (None, 1)):
        state = new_game(deck=(), cards={}, enemies=enemies,
                         enemy_rows=(0, 0, 1, 2), boss_enemy_index=3)
        state.rng = RNG(seed)
        if dead is not None:
            state.enemy_members[dead].hp = 0
        with _target_enemy(state, 2):
            _resolve(state, Effect(EffectType.APPLY_POISON, existing, Target.ENEMY))
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        _trigger(state, Trigger.TURN_START_AFTER_DRAW)
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]
        cases.append({"stacks": stacks, "existing": existing, "seed": seed, "dead": dead,
            "targets": [a.enemy_index for a in actions],
            "choices": [{"target": a.enemy_index, "after": snapshot(step(state, a))} for a in actions]})
    return {"schema_version": 1, "reference": "actual Noxious Fumes AOE POWER and all row choices",
        "classification": "python_callback_non_scarce_parity_with_recorded_printed_row_correction", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/noxious_fumes_area.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
