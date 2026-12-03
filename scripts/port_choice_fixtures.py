"""Legal chosen-card subsets and results through actual Python card plays."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step


def fixtures():
    cases = []
    for count in range(4):
        for minimum, maximum in ((0, 1), (1, 1), (0, 2), (2, 2)):
            card = CardDefinition("play", 1, (
                Effect(EffectType.EXHAUST_CHOSEN_CARDS, maximum, Target.SELF, min_chosen_cards=minimum),
                Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
            ))
            hand = [str(i) for i in range(count)]
            cards = {key: CardDefinition(key, 0, ()) for key in hand}
            cards["play"] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand = ["play"] + hand
            state.energy = 3
            actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
            results = []
            for action in actions:
                after = step(state, action)
                results.append({"selected": [hand[i] for i in action.hand_indices],
                                "hand": after.hand, "discard": after.discard_pile,
                                "exhaust": after.exhaust_pile, "energy": after.energy})
            cases.append({"minimum": minimum, "maximum": maximum, "hand": hand, "results": results})
    return {"schema_version": 1, "classification": "python_parity",
            "reference": "engine.legal_actions and step/PlayCard", "cases": cases}


def retention_fixtures(power=None, *, stack_values=(1, 2, 4)):
    """Actual chosen-Retain picker and discard boundary, including forced grants."""
    from itertools import product
    from unittest.mock import patch
    from spire_rl.game import ChooseRetainCards
    from spire_rl.game.engine import _finish_end_turn_after_effects, _resolve
    from spire_rl.game.rng import RNG
    cases = []
    for stacks, hand, forced, seed in product(stack_values,
        ((), ("innate",), ("a", "innate", "b"), ("a", "innate", "ethereal", "b")), (False, True), (0, 42)):
        cards = {key: CardDefinition(key, 0, (), retain=key == "innate", ethereal=key == "ethereal") for key in hand}
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.rng = list(hand), RNG(seed)
        forced_copies = ["a"] if forced and "a" in hand else []
        state.forced_retain_hand_indices = {hand.index(k) for k in forced_copies}
        effect = Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power) if power else Effect(EffectType.GAIN_CHOSEN_RETAIN, stacks, Target.SELF)
        _resolve(state, effect)
        results = []
        with patch("spire_rl.game.engine._finish_end_turn_enemy_phase"):
            _finish_end_turn_after_effects(state)
            actions = [a for a in legal_actions(state) if isinstance(a, ChooseRetainCards)]
            for action in actions or [None]:
                done = step(state, action) if action is not None else state
                ethereal_retained = "ethereal" in done.hand
                results.append({"selected": [state.hand[i] for i in action.hand_indices] if action is not None else [],
                    "hand": [key for key in done.hand if key != "ethereal"], "discard": done.discard_pile,
                    "exhaust": [*done.exhaust_pile, *(["ethereal"] if ethereal_retained else [])],
                    "retained": sorted(done.hand[i] for i in done.retained_hand_indices if done.hand[i] != "ethereal"),
                    "rng_state": done.rng.state})
        candidates = [k for k in hand if k != "innate" and k not in forced_copies]
        cases.append({"stacks": stacks, "hand": hand, "forced": forced_copies, "seed": seed,
                      "candidates": candidates, "results": results})
    return {"schema_version": 1, "reference": f"actual {power.key if power else 'GAIN_CHOSEN_RETAIN'}; legal_actions/ChooseRetainCards and end-turn discard; enemy phase mocked at boundary; Ethereal overrides Retain (p.24)", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--retain", action="store_true")
    source.add_argument("--retain-power", help="card module exporting a chosen-retention POWER")
    args = parser.parse_args()
    if args.retain_power:
        power = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.retain_power}").POWER
        data, name = retention_fixtures(power), args.retain_power + "_power"
    elif args.retain:
        data, name = retention_fixtures(), "retention_choice"
    else:
        data, name = fixtures(), "choices"
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
