"""Actual Malaise plays: all legal X payments, targets, token caps and Exhaust."""
import itertools
import json
from pathlib import Path
from spire_rl.game import Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.malaise import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, energy, weak, pool, seed in itertools.product((CARD, UPGRADED), (0, 2, 6), (0, 3), (0, 29), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, enemies=tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2)))
        for i in range(2):
            with _target_enemy(state, i):
                _resolve(state, Effect(EffectType.APPLY_WEAK, weak, Target.ENEMY))
        with _target_enemy(state, 1):
            _resolve(state, Effect(EffectType.APPLY_POISON, pool, Target.ENEMY))
        state.hand, state.energy, state.rng = [card.key], energy, RNG(seed)
        actions = [a for a in legal_actions(state) if isinstance(a, PlayCard)]
        outcomes = []
        for action in actions:
            after = step(state, action)
            enemies = []
            for i, member in enumerate(after.enemy_members):
                active = i == after.active_enemy_index
                enemies.append({"weak": after.enemy_weak if active else member.weak,
                                "poison": after.enemy_poison if active else member.poison})
            outcomes.append({"x_energy": action.x_energy, "target": action.enemy_index,
                             "energy": after.energy, "enemies": enemies,
                             "exhaust": after.exhaust_pile, "rng_state": after.rng.state})
        cases.append({"key": card.key, "energy": energy, "weak": weak, "pool": pool,
                      "seed": seed, "outcomes": outcomes})
    return {"schema_version": 1, "reference": "actual Malaise CARD/UPGRADED; all legal PlayCard X values and targets",
            "classification": "python_malaise_token_payment_and_exhaust_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/malaise.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
