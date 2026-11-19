"""Actual Concentrate legal subsets, including empty selections and mixed-cost discards."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.concentrate import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count, energy in product((0, 1, 3), (0, 4, 6)):
            hand = [f"held-{i}" for i in range(count)]
            costs = {key: (i + 1) % 3 for i, key in enumerate(hand)}
            cards = {key: CardDefinition(key, cost, ()) for key, cost in costs.items()}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy = [card.key] + hand, energy
            state.retained_hand_indices = set(range(1, len(state.hand)))
            actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
            results = []
            for action in actions:
                after = step(state, action)
                results.append({"selected": [hand[i] for i in action.hand_indices], "hand": after.hand,
                                "discard": after.discard_pile, "exhaust": after.exhaust_pile,
                                "energy": after.energy, "manual_discards": after.cards_discarded_this_turn,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices)})
            cases.append({"key": card.key, "hand": hand, "costs": costs, "energy": energy, "results": results})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.concentrate; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/concentrate.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
