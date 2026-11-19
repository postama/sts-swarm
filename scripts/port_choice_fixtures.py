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


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/choices.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
