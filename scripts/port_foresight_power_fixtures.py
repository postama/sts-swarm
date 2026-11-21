"""Actual Foresight callbacks and all Scry choices, isolated from the normal turn draw."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseScryDiscards, Effect, EffectType, Target, Trigger, legal_actions, new_game, step
from spire_rl.game.content.board_game.powers.foresight import POWER
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "revealed": state.pending_scry_cards, "stacks": state.power_stacks.get(POWER.key, 0),
            "rng_state": state.rng.state}


def fixtures():
    cases = []
    for stacks, size, seed in itertools.product((0, 1, 2, 3, 4, 99), (0, 1, 3, 5), (0, 42)):
        draw = [f"d{i}" for i in range(size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ["held", "old"]}
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile, state.rng = ["held"], draw, ["old"], RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        _trigger(state, Trigger.TURN_START)
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseScryDiscards)]
        cases.append({"stacks": stacks, "draw": draw, "seed": seed, "waiting": snapshot(state),
                      "results": [{"selected": [state.pending_scry_cards[i] for i in a.revealed_indices],
                                   "after": snapshot(step(state, a))} for a in actions]})
    return {"schema_version": 1, "reference": "powers.foresight; APPLY_POWER and isolated TURN_START callback",
            "comparison_scope": "callback reveal/choice/piles, not full turn timing or normal draw",
            "classification": "python_callback_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/foresight_power.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
