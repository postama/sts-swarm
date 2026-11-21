"""Actual Bouncing Flask plays, all successive target combinations and shared caps."""
import itertools
import json
from pathlib import Path
from spire_rl.game import ChooseEnemyTarget, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.bouncing_flask import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG
from scripts.port_poison_fixtures import snapshot


def describe(state):
    return {**snapshot(state), "energy": state.energy, "hand": state.hand,
            "discard": state.discard_pile,
            "targets": [a.enemy_index for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]}


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2))
    for card, existing, energy, seed, dead in itertools.product(
        (CARD, UPGRADED), (0, 29, 30), (1, 2), (0, 42), (None, 1)
    ):
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
        if dead is not None:
            state.enemy_members[dead].hp = 0
        _resolve(state, Effect(EffectType.APPLY_POISON, existing, Target.ENEMY))
        state.hand, state.energy, state.rng = [card.key], energy, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        waiting = step(state, PlayCard(0)) if played else state
        paths = []
        def walk(current, path, checkpoints):
            actions = [a for a in legal_actions(current) if isinstance(a, ChooseEnemyTarget)]
            if not actions:
                paths.append({"targets": path, "checkpoints": checkpoints})
                return
            for action in actions:
                after = step(current, action)
                walk(after, path + [action.enemy_index], checkpoints + [describe(after)])
        if played:
            walk(waiting, [], [])
        cases.append({"key": card.key, "existing": existing, "energy": energy,
                      "seed": seed, "dead": dead, "played": played,
                      "waiting": describe(waiting), "paths": paths})
    return {"schema_version": 1, "reference": "actual Bouncing Flask CARD/UPGRADED and all sequential choices",
            "classification": "python_resource_parity_with_parent_count_and_cleanup_timing_distinction", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/bouncing_flask.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
