"""Shared Scry reveal and every subset discard from actual Python effect/choice transitions."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseScryDiscards, Effect, EffectType, Target, legal_actions, new_game, step
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"draw": state.draw_pile, "discard": state.discard_pile, "hand": state.hand,
            "revealed": state.pending_scry_cards, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for count, size, blocked, seed in itertools.product((0, 1, 2, 5), (0, 1, 3), (False, True), (0, 42)):
        draw = [f"d{i}" for i in range(size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ["held", "old"]}
        state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = ["held"], list(draw), ["old"]
        state.no_draw, state.rng = blocked, RNG(seed)
        _resolve(state, Effect(EffectType.SCRY, count, Target.SELF))
        waiting = snapshot(state)
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseScryDiscards)]
        cases.append({"count": count, "draw": draw, "blocked": blocked, "seed": seed,
                      "waiting": waiting, "results": [
                          {"selected": [state.pending_scry_cards[i] for i in a.revealed_indices],
                           "after": snapshot(step(state, a))} for a in actions]})
    return {"schema_version": 1, "classification": "python_mechanic_parity",
            "reference": "engine._resolve/SCRY; legal_actions and step/ChooseScryDiscards", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/scry.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
