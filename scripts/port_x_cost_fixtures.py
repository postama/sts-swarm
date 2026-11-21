"""Generic chosen-X plays: payment, following energy gain and two typed X quantities."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for minimum, energy, seed in itertools.product((0, 1), (0, 1, 3, 6), (0, 42)):
        card = CardDefinition("x", -1, (
            Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
            Effect(EffectType.APPLY_WEAK, 0, Target.ENEMY, x_amount_per_energy=1),
            Effect(EffectType.APPLY_POISON, 1, Target.ENEMY, x_amount_per_energy=1)
        ), min_x_energy=minimum)
        state = new_game(deck=(), cards={"x": card}, enemies=tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(2)))
        state.hand, state.energy, state.rng = ["x"], energy, RNG(seed)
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
                             "discard": after.discard_pile, "rng_state": after.rng.state})
        cases.append({"minimum": minimum, "energy": energy, "seed": seed, "outcomes": outcomes})
    return {"schema_version": 1, "reference": "actual generic -1-cost CardDefinition; all legal PlayCard choices",
            "classification": "python_chosen_x_payment_and_typed_quantity_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/x_cost.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
